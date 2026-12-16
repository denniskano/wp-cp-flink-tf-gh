# El statement de conciliación (versión 2), explicado parte por parte

Para quien sabe SQL pero no ha trabajado con Flink. Sigue el mismo orden que la explicación de la versión 1:

- sección 1: los conceptos de Flink que cambian o se agregan en esta versión;
- secciones 2 a 8: el statement de arriba abajo;
- sección 9: cómo se ejecuta;
- sección 10: órdenes en el tiempo, con ventanas superpuestas y duplicados;
- secciones 11 y 12: observaciones y evaluación técnica;
- sección 13: glosario.

Documentos relacionados:

- [statement-v2.md](statement-v2.md): el SQL tal como se recibió, por qué resuelve el error, comparación con la versión 1, problemas de negocio, casos de prueba y correo.
- [reconciliacion-statement-explicado.md](reconciliacion-statement-explicado.md): la versión 1 explicada. Su sección 1 (topic = tabla, tipos Avro, consulta continua, changelog, estado) aplica igual a esta versión y no se repite aquí.
- Diagrama: [statement-v2.drawio](statement-v2.drawio) / [statement-v2.png](statement-v2.png).

Entorno: Confluent Cloud for Apache Flink, cluster Kafka Dedicated `AZURE_EU2_DESA_KAFKA01` en el environment `bcp_desa`.

---

## 0. Qué hace, en términos de negocio

Concilia **órdenes de pago** (`azc-apti-payment-order`, "TUPI") contra **movimientos de cuenta del core** (`azc-apsy-account-movements-encrypted`).

Para cada orden en estado final busca movimientos del core que:

- tengan el mismo `operationNumber` y la misma `movementDate`;
- hayan sido registrados por un usuario que empieza con `5V`;
- **se hayan publicado en Kafka** entre la publicación de la orden y 10 minutos después.

Por **cada movimiento** que cumple escribe una fila en `azc-apti-online-account-reconciliation`. Si no encuentra ninguno, escribe una sola fila marcada como no encontrada. Cada fila lleva:

- `reconciliationStatus`: `Aceptado` si hubo movimiento, `Rechazado / no encontrado` si no.
- `reconciliationFlag`: un código `F0` a `F4` que cruza el estado de la orden con lo encontrado.
- `operationType` con una `E` al final si el movimiento es un extorno de crédito.

Diferencia clave con la versión 1: **ya no hay un resultado por orden**. Hay un resultado por cada par orden-movimiento.

![Statement versión 2](statement-v2.png)

---

## 1. Lo nuevo de Flink que hay que saber para esta versión

### 1.1 `$rowtime` y su watermark

Cada tabla de Confluent Cloud trae la columna de sistema `$rowtime`: el **timestamp del record Kafka**. Normalmente es la hora en que el productor envió el mensaje. Pero el productor **puede fijarlo a mano**, por ejemplo con la hora de la operación, y eso depende de cómo está configurado el productor y el tópico (`message.timestamp.type`).

`$rowtime` es un **atributo de tiempo**: Flink le calcula un watermark. El de Confluent por defecto:

- se calcula **por partición** de Kafka;
- tolera un desorden fijo de **180 milisegundos**: supone que no van a llegar mensajes con timestamp más de 180 ms anterior al más reciente que vio en esa partición;
- el watermark de un operador es el **mínimo** entre todas las particiones de todas sus entradas. Si una partición se atrasa, se atrasa todo.

Lo que llega **detrás** del watermark se considera **tardío**. Las operaciones de tiempo, como el interval join, lo descartan sin error.

### 1.2 Particiones sin tráfico (idleness)

Si una partición no recibe mensajes, su watermark no avanza y frena al resto. Confluent tiene **detección progresiva de inactividad**: después de un tiempo sin mensajes (hasta 5 minutos por defecto) la marca como inactiva y la ignora para el cálculo. Se puede fijar con `sql.tables.scan.idle-timeout` en las `properties` del YAML del statement.

### 1.3 Interval join

Un join en el que, además de igualar claves, se exige que los tiempos de las dos filas estén a una distancia acotada:

```sql
ON a.k = b.k
AND b.t BETWEEN a.t - INTERVAL 'x' AND a.t + INTERVAL 'y'
```

Si `a.t` y `b.t` son atributos de tiempo, Flink lo ejecuta como **interval join**:

- **Emite solo inserciones** (`+I`). Nunca corrige lo que ya emitió.
- **Limpia el estado solo**: cuando el watermark pasa el final del rango de una fila, la borra. No necesita `sql.state-ttl`.
- En un **`LEFT`** interval join, una fila izquierda sin match se emite con `NULL`s **una vez**, cuando el watermark pasa el final de su rango.
- Lo que llega fuera de tiempo (detrás del watermark) se descarta.

Si `a.t` o `b.t` **no** son atributos de tiempo (por ejemplo, salen de `TO_TIMESTAMP(...)`), Flink no da error: lo ejecuta como join normal, con estado infinito y correcciones. Fue lo que pasó en la versión 1.

### 1.4 Ventanas por fila, no ventanas fijas

Un interval join **no** divide el tiempo en bloques fijos como `TUMBLE` (10:00–10:10, 10:10–10:20…). **Cada orden abre su propia ventana**, que empieza en su `$rowtime`. Las ventanas de órdenes distintas se **superponen** libremente. Esto importa cuando hay mensajes repetidos de la misma orden (sección 7.4).

### 1.5 Desde dónde arranca el statement

Por defecto, en Confluent cada tabla se lee desde **`earliest-offset`**: el principio del tópico. Al desplegar por primera vez, el statement procesa **todo el histórico** antes de llegar a los mensajes nuevos. Se cambia con `sql.tables.scan.startup.mode` en las `properties` del statement.

---

## 2. Estructura general

```sql
INSERT INTO `azc-apti-online-account-reconciliation` ( ...14 columnas... )
WITH tupi_ranked AS (...),   -- órdenes filtradas + termId parseado + $rowtime
     tupi_final  AS (...),   -- + tupiStatus
     core_final  AS (...),   -- movimientos de usuarios 5V + $rowtime
     matched     AS (...)    -- LEFT interval join + marca de extorno + coreFound
SELECT ... FROM matched m;   -- reconciliationStatus y reconciliationFlag
```

```mermaid
flowchart LR
    PO["azc-apti-payment-order"] --> TR["tupi_ranked<br/>filtro termId + estado<br/>event_time = $rowtime"]
    TR --> TF["tupi_final<br/>tupiStatus"]
    MV["azc-apsy-account-movements-encrypted"] --> CF["core_final<br/>operationUser LIKE '5V%'<br/>event_time = $rowtime"]
    TF --> M["matched<br/>LEFT interval join (10 min)<br/>extorno → operationType + E"]
    CF --> M
    M --> S["SELECT final<br/>status + flag"]
    S --> OUT["azc-apti-online-account-reconciliation"]
```

Respecto de la versión 1: desaparecen el `GROUP BY`, los `MAX(...)` y `TO_TIMESTAMP`; aparecen `SPLIT`, el filtro `5V%` y la marca de extorno por glosa.

---

## 3. `INSERT INTO` con lista de columnas

Igual que en la versión 1 (ver su sección 3): las columnas se asignan **por posición**, los `ROW` (`amount`, `transfer`, `transaction`…) se copian tal cual desde la orden, y las columnas `NOT NULL` del destino (`orderStatusIdentifier`, `reconciliationStatus`, `reconciliationFlag`) siempre salen de un `CASE` con `ELSE`.

Hay una excepción nueva: `operationType` ahora puede salir `NULL` aunque la orden lo traiga, si se le aplica `CONCAT` con un valor nulo (sección 7.5). En el destino es nullable, así que no falla; solo se pierde el dato.

---

## 4. `tupi_ranked`: órdenes de pago filtradas

```sql
tupi_ranked AS (
    SELECT
        CAST(amount.amountValue AS DOUBLE) AS movementAmount,
        movementDate,
        movementTime,
        amount, payerReference, payerAccountReference, payeeReference, payeeAccountReference,
        transfer, feeReference, transaction,
        CASE
            WHEN UPPER(TRIM(SPLIT(termId, '|')[1])) = 'FALSE'
                THEN COALESCE(TRIM(SPLIT(termId, '|')[2]), '')
            ELSE ''
        END AS termId,
        operationNumber, operationType, orderStatusIdentifier,
        $rowtime AS event_time
    FROM `azc-apti-payment-order`
    WHERE
        COALESCE(UPPER(TRIM(SPLIT(termId, '|')[1])), 'FALSE') <> 'TRUE'
        AND orderStatusIdentifier IN ('COMPLETED', 'REJECTED', 'DEEMED')
)
```

Sin estado: Flink lo aplica a cada mensaje y sigue.

**`SPLIT(termId, '|')`**: parte el string por `|` y devuelve un `ARRAY<STRING>`. `'FALSE|T123'` da `['FALSE', 'T123']`. Si `termId` es `NULL`, devuelve `NULL`.

**`[1]`, `[2]`**: acceso por índice. En Flink los arreglos **empiezan en 1**, no en 0. Un índice fuera de rango devuelve `NULL` en lugar de fallar: `SPLIT('T123', '|')[2]` es `NULL`.

**`TRIM(x)`** quita espacios al principio y al final. **`UPPER(x)`** pasa a mayúsculas. Juntos hacen que `' false '` y `'False'` cuenten como `'FALSE'`.

**El `WHERE` sobre `termId`**:

```sql
COALESCE(UPPER(TRIM(SPLIT(termId, '|')[1])), 'FALSE') <> 'TRUE'
```

Se lee de adentro hacia afuera: la primera parte de `termId`, sin espacios, en mayúsculas; si es `NULL`, se toma como `'FALSE'`; la orden pasa si eso **no** es `'TRUE'`. El `COALESCE` evita la trampa de la lógica de tres valores: `NULL <> 'TRUE'` da `UNKNOWN` y el `WHERE` descartaría la fila.

**El `CASE` de `termId`** reemplaza el valor original:

| `termId` de entrada | `[1]` normalizado | ¿Pasa el `WHERE`? | `termId` de salida |
|---|---|---|---|
| `FALSE\|T123` | `FALSE` | Sí | `T123` |
| `false \| T123` | `FALSE` | Sí | `T123` |
| `FALSE` (sin `\|`) | `FALSE` | Sí | `''` (`[2]` es `NULL` → `COALESCE`) |
| `TRUE\|T123` | `TRUE` | **No** | — |
| `NULL` | `NULL` | Sí (`COALESCE` → `'FALSE'`) | `''` |
| `T123` (sin `\|`) | `T123` | Sí | `''`: se pierde el valor |
| `TUPIREG` | `TUPIREG` | Sí | `''` |

La misma columna se llama `termId` en la entrada y en la salida, pero con contenido distinto. Dentro del `SELECT`, el `CASE` usa el `termId` **original** de la tabla; el alias nuevo recién existe para los CTEs siguientes.

**`orderStatusIdentifier IN (...)`**: solo pasan estados finales, distinguiendo mayúsculas.

**`$rowtime AS event_time`**: el tiempo de la orden pasa a ser el timestamp del record Kafka, no la fecha y hora de la operación. Al renombrarlo con `AS`, sigue siendo atributo de tiempo: Flink lo conserva mientras no se le aplique ninguna función.

**`movementDate`, `movementTime`**: se leen como columnas de primer nivel. En el schema que nos pasaron existen solo dentro de `transfer`, pero el error de la versión 1 los lista como columnas propias del `GroupAggregate`, así que **la tabla real sí los tiene**. El schema compartido está desactualizado; para revisar con certeza hace falta el `SHOW CREATE TABLE`.

**`CAST(amount.amountValue AS DOUBLE) AS movementAmount`** y **`movementTime`**: se calculan y no se usan más adelante. El optimizador los descarta.

**Nombre `tupi_ranked`**: no hay ningún ranking. Si llegan dos mensajes de la misma orden, pasan los dos.

---

## 5. `tupi_final`: estado normalizado de la orden

```sql
tupi_final AS (
    SELECT ...todas las columnas de tupi_ranked...,
        CASE
            WHEN UPPER(orderStatusIdentifier) = 'COMPLETED' THEN 'ACCEPTED'
            WHEN UPPER(orderStatusIdentifier) = 'REJECTED'  THEN 'REJECTED'
            ELSE 'PENDING'
        END AS tupiStatus
    FROM tupi_ranked
)
```

| `orderStatusIdentifier` | `tupiStatus` |
|---|---|
| `COMPLETED` | `ACCEPTED` |
| `REJECTED` | `REJECTED` |
| `DEEMED` | `PENDING` (por el `ELSE`) |

En la versión 1 el `ELSE 'PENDING'` nunca se cumplía. Ahora sí: **todas las órdenes `DEEMED` caen ahí**, y eso activa los flags `F0` y `F2` (sección 8).

El `UPPER` no tiene efecto: el `WHERE` anterior ya dejó pasar solo los tres valores exactos en mayúsculas.

---

## 6. `core_final`: movimientos del core

```sql
core_final AS (
    SELECT
        operationNumber, tbr, operationType, operationReference,
        TRY_CAST(REPLACE(movementAmount, ',', '.') AS DOUBLE) AS movementAmount,
        termId, movementDate,
        $rowtime AS event_time
    FROM `azc-apsy-account-movements-encrypted`
    WHERE TRIM(operationUser) LIKE '5V%'
)
```

Sin estado.

**`LIKE '5V%'`**: el `%` significa "cualquier cosa después". Pasan `'5V001'`, `'5VABC'`, `'5V'`. `LIKE` **distingue mayúsculas**: `'5v001'` no pasa. El `TRIM` previo hace que `'  5V001'` sí pase.

**`operationType`** del core: tipo de movimiento (`C` crédito, `D` débito). **`operationReference`**: la glosa, un texto libre. Se usan en `matched` para detectar extornos.

**`$rowtime AS event_time`**: igual que en la orden, el tiempo del movimiento es cuándo se publicó en Kafka.

**Ya no se usa el campo `extorno`** del schema, que en la versión 1 definía `isReversal`.

**Columnas que no se usan después:** `tbr`, `termId`, `movementAmount`. El `TRY_CAST(REPLACE(...))` de `movementAmount` está explicado en la versión 1 (sección 6); acá además se descarta.

---

## 7. `matched`: el interval join (el corazón del statement)

```sql
matched AS (
    SELECT
        p.amount, p.payerReference, ..., p.termId, p.operationNumber,
        CASE
            WHEN UPPER(TRIM(c.operationType)) = 'C'
             AND UPPER(TRIM(c.operationReference)) = 'EXTORNO'
            THEN CONCAT(p.operationType, 'E')
            ELSE p.operationType
        END AS operationType,
        p.orderStatusIdentifier, p.event_time, p.tupiStatus,
        CASE WHEN c.operationNumber IS NOT NULL THEN 1 ELSE 0 END AS coreFound
    FROM tupi_final p
    LEFT JOIN core_final c
        ON p.operationNumber = c.operationNumber
        AND p.movementDate = c.movementDate
        AND c.event_time BETWEEN p.event_time
                             AND p.event_time + INTERVAL '10' MINUTE
)
```

### 7.1 Qué calcula, como si fuera una base de datos

Para cada orden `p`, todos los movimientos `c` con la misma clave publicados dentro de los 10 minutos siguientes. Como es `LEFT JOIN`:

- **0 movimientos**: 1 fila, con las columnas de `c` en `NULL`.
- **N movimientos**: **N filas**, una por movimiento.

No hay `GROUP BY` después: cada fila del join llega al destino.

### 7.2 Las condiciones del join

- **`p.operationNumber = c.operationNumber` y `p.movementDate = c.movementDate`**: clave del join. Flink reparte los mensajes de ambos tópicos por esta clave para que una orden y sus movimientos terminen en la misma tarea. Las órdenes con `operationNumber` nulo nunca hacen match. Ninguna de las dos claves pasa por `TRIM`: si el core las trae con espacios o ceros a la izquierda, no hay match (sección 12).
- **`c.event_time BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE`**: los dos lados son `$rowtime`, o sea atributos de tiempo, y el rango tiene dos límites. Con eso Flink reconoce un **interval join** (sección 1.3).
  - `BETWEEN` incluye los extremos: un movimiento publicado en el mismo milisegundo que la orden, o justo a los 10 minutos, entra.
  - El rango solo mira **hacia adelante**: un movimiento publicado antes que la orden, aunque sea por 1 segundo, no entra.
- La igualdad de `movementDate` sigue dejando fuera los cruces de medianoche.

### 7.3 Cómo lo ejecuta Flink

El operador guarda en estado las filas de los dos lados, pero **solo mientras pueden hacer match**:

| Llega | Qué hace | Hasta cuándo lo guarda |
|---|---|---|
| Una **orden** con tiempo `t` | La compara con los movimientos guardados de su clave con tiempo en `[t, t+10 min]`. Emite `+I` por cada uno | Hasta que el watermark pasa `t + 10 min` |
| Un **movimiento** con tiempo `m` | Lo compara con las órdenes guardadas de su clave con `t` en `[m-10 min, m]`. Emite `+I` por cada una | Hasta que el watermark pasa `m` (ninguna orden futura puede tener `t ≤ m`) |
| **Avanza el watermark** | Borra las filas que ya no pueden hacer match. Si una orden se borra **sin haber tenido ningún match**, emite `+I` (orden + `NULL`s) | — |

Consecuencias:

- **Los matches salen enseguida**, cuando llega la segunda pieza.
- **Las órdenes sin match salen tarde**: como mínimo 10 minutos después de su `$rowtime`, más lo que tarde el watermark en avanzar en **ambos** tópicos y en **todas** sus particiones.
- **No hay correcciones**: una orden que ya salió como "no encontrada" no se cambia aunque después llegue su movimiento. Ese movimiento llega tarde y se descarta.
- **El estado está acotado**: unos 10 minutos de órdenes y lo que el watermark tarde en avanzar de movimientos.

### 7.4 Ventanas superpuestas: todos contra todos dentro de la clave

Cada orden tiene su propia ventana (sección 1.4). Entre órdenes con distinta clave la superposición no importa: un movimiento solo se compara con su misma clave. Pero **con la misma clave el join es todos contra todos**:

| Mensajes de la orden (misma clave) | Movimientos en las ventanas | Filas al destino |
|---|---|---|
| 1 | 1 | 1 |
| 1 | 2 (normal + extorno) | 2 |
| 2 (reintento del productor, o un cambio de estado) | 1 | **2**: el mismo movimiento cae en las dos ventanas |
| 2 | 2 | **4** |

Si el productor de órdenes publica la misma orden más de una vez, cada mensaje genera su propio resultado. Para una fila por orden habría que deduplicar las órdenes antes del join (`ROW_NUMBER() … ORDER BY $rowtime ASC`, `WHERE rn = 1`, que sigue siendo append).

### 7.5 La marca de extorno

```sql
CASE
    WHEN UPPER(TRIM(c.operationType)) = 'C'
     AND UPPER(TRIM(c.operationReference)) = 'EXTORNO'
    THEN CONCAT(p.operationType, 'E')
    ELSE p.operationType
END AS operationType
```

| Movimiento del core | `operationType` de salida (orden con tipo `TRF`) |
|---|---|
| Sin match (`c` en `NULL`) | `TRF` (la condición da `UNKNOWN` → `ELSE`) |
| Normal | `TRF` |
| Crédito con glosa `EXTORNO` | `TRFE` |
| Crédito con glosa `Extorno pago` | `TRF`: la glosa tiene que ser exactamente `EXTORNO` |
| Débito con glosa `EXTORNO` | `TRF`: solo cuenta el crédito |

**`CONCAT(a, b)`** devuelve `NULL` si cualquier argumento es `NULL`. Si la orden no tiene `operationType`, un extorno la deja en `NULL`.

El extorno **ya no anula** la conciliación como en la versión 1: solo agrega la `E`, y la fila del extorno igual sale `Aceptado`.

### 7.6 `coreFound`

`CASE WHEN c.operationNumber IS NOT NULL THEN 1 ELSE 0 END`: 1 si la fila tiene movimiento, 0 si es la fila de "sin match" del `LEFT JOIN`. Es confiable porque `operationNumber` es obligatorio en el schema del core: solo es `NULL` cuando no hubo match.

Es por fila, no por orden: ya no hay `MAX(...)` que resuma.

---

## 8. `SELECT` final: estado y flag de conciliación

```sql
SELECT
    m.amount, ..., m.operationType,
    m.tupiStatus AS orderStatusIdentifier,
    CASE WHEN m.coreFound = 1 THEN 'Aceptado'
         ELSE 'Rechazado / no encontrado' END AS reconciliationStatus,
    CASE
        WHEN m.tupiStatus = 'PENDING'  AND m.coreFound = 0 THEN 'F0'
        WHEN m.tupiStatus = 'PENDING'  AND m.coreFound = 1 THEN 'F2'
        WHEN m.tupiStatus = 'ACCEPTED' AND m.coreFound = 0 THEN 'F3'
        WHEN m.tupiStatus = 'REJECTED' AND m.coreFound = 1 THEN 'F4'
        ELSE 'F1'
    END AS reconciliationFlag
FROM matched m;
```

Sin estado. Como todo lo que llega es `+I`, todo lo que sale es `+I`: es compatible con el tópico destino append.

**`orderStatusIdentifier`** recibe `tupiStatus` (`ACCEPTED`, `REJECTED`, `PENDING`), no el valor original (`COMPLETED`, `REJECTED`, `DEEMED`).

**`reconciliationStatus`** depende solo de si hubo movimiento. Un extorno también da `Aceptado`.

**`reconciliationFlag`**, con todas las combinaciones:

| Orden original | `tupiStatus` | Movimiento | Flag | Lectura |
|---|---|---|---|---|
| `COMPLETED` | `ACCEPTED` | No | `F3` | Descuadre: completada sin movimiento |
| `COMPLETED` | `ACCEPTED` | Sí | `F1` (por `ELSE`) | Cuadra |
| `REJECTED` | `REJECTED` | Sí | `F4` | Descuadre: rechazada con movimiento |
| `REJECTED` | `REJECTED` | No | `F1` (por `ELSE`) | Cuadra |
| `DEEMED` | `PENDING` | No | `F0` | Nuevo respecto de la versión 1 |
| `DEEMED` | `PENDING` | Sí | `F2` | Nuevo respecto de la versión 1 |

`F1` es un "todo lo demás": junta los dos casos que cuadran y cualquier combinación futura que nadie haya previsto.

---

## 9. Cómo se ejecuta: el plan físico

```mermaid
flowchart LR
    S1["Source<br/>payment-order"] --> C1["Calc<br/>SPLIT + WHERE + CASE"]
    S2["Source<br/>account-movements"] --> C2["Calc<br/>LIKE '5V%'"]
    C1 -- "hash por operationNumber, movementDate" --> J["IntervalJoin (LEFT)<br/>estado: ~10 min de órdenes<br/>+ movimientos hasta el watermark"]
    C2 -- "hash por operationNumber, movementDate" --> J
    J --> C3["Calc<br/>extorno + status + flag"]
    C3 --> K["Sink<br/>online-account-reconciliation"]
```

| Operador | Parte del statement | Estado | Cambios que emite |
|---|---|---|---|
| Source + Calc (orden) | `tupi_ranked`, `tupi_final` | No | `+I` |
| Source + Calc (core) | `core_final` | No | `+I` |
| IntervalJoin | `LEFT JOIN` de `matched` | Sí, **acotado** por el watermark | `+I` |
| Calc final | `CASE` de `matched` y `SELECT` final | No | `+I` |
| Sink | `INSERT INTO` | No | Recibe solo `+I` → compatible con el tópico append |

Cómo confirmarlo antes de desplegar, en el SQL workspace:

```sql
EXPLAIN
INSERT INTO `azc-apti-online-account-reconciliation` (...)
WITH ... SELECT ...;
```

Lo esperado en `== Physical Plan ==` (forma aproximada; los números y operadores intermedios pueden variar):

```
StreamSink
  +- StreamCalc
    +- StreamIntervalJoin
      +- StreamExchange
      :  +- StreamCalc
      :    +- StreamTableSourceScan   (azc-apti-payment-order)
      +- StreamExchange
        +- StreamCalc
          +- StreamTableSourceScan   (azc-apsy-account-movements-encrypted)
```

| Si en el plan aparece | Significa |
|---|---|
| `StreamIntervalJoin` | Interval join reconocido. Correcto |
| `StreamJoin` | Join normal: la condición de tiempo no se reconoció. Vuelve el error de despliegue |
| `Changelog mode: append` en el `StreamSink` | Solo inserciones. Correcto |
| `Changelog mode: retract` en cualquier nodo | Algo produce correcciones |

---

## 10. Órdenes en el tiempo

Las horas son `$rowtime` (publicación en Kafka). Para simplificar, el watermark sigue de cerca al último mensaje recibido en ambos tópicos.

### 10.1 Orden con movimiento normal y extorno

Orden `OP-123`, `COMPLETED`, tipo `TRF`.

| Momento | Llega | IntervalJoin | Al destino |
|---|---|---|---|
| 14:00:00 | Orden `OP-123` | La guarda; ventana 14:00:00 – 14:10:00. No hay movimientos guardados | Nada todavía |
| 14:02:30 | Movimiento normal | Match | `+I` `TRF`, `Aceptado`, `F1` |
| 14:06:10 | Movimiento crédito, glosa `EXTORNO` | Match | `+I` `TRFE`, `Aceptado`, `F1` |
| 14:12:00 | Otro movimiento de `OP-123` | Fuera de la ventana | Nada |
| ~14:10 + | Watermark pasa 14:10:00 | Borra la orden. Ya tuvo match: no emite la fila con `NULL`s | Nada |

Resultado: **dos filas `Aceptado`** para una orden, distinguibles solo por la `E`. En la versión 1 esta orden terminaba como `Rechazado / no encontrado`, después de tres correcciones.

### 10.2 Orden sin movimiento

Orden `OP-456`, `COMPLETED`.

| Momento | Llega | IntervalJoin | Al destino |
|---|---|---|---|
| 14:00:00 | Orden `OP-456` | La guarda; ventana hasta 14:10:00 | Nada |
| 14:00 – 14:10 | Ningún movimiento de `OP-456` | — | Nada |
| 14:10:00 + espera | Watermark de **ambos** tópicos pasa 14:10:00 | Borra la orden sin match: emite con `NULL`s | `+I` `Rechazado / no encontrado`, `F3` |
| 14:13:00 | Llega el movimiento de `OP-456` (atrasado) | Tardío: se descarta | Nada. La orden queda "no encontrada" |

Si el tópico del core no recibe mensajes de 14:05 a 15:00 (por ejemplo, entre cargas de archivos), el watermark se frena hasta que la detección de inactividad marque esas particiones como inactivas (hasta 5 minutos por defecto). La fila de `OP-456` sale con ese retraso.

### 10.3 Orden publicada dos veces

Orden `OP-789` publicada a las 14:00:00 y otra vez a las 14:03:00 (reintento). Movimiento a las 14:05:00.

| Momento | Llega | IntervalJoin | Al destino |
|---|---|---|---|
| 14:00:00 | `OP-789` (1.º mensaje) | Ventana 14:00 – 14:10 | Nada |
| 14:03:00 | `OP-789` (2.º mensaje) | Ventana 14:03 – 14:13 | Nada |
| 14:05:00 | Movimiento | Cae en **las dos** ventanas: 2 matches | `+I` `Aceptado`, `F1`<br/>`+I` `Aceptado`, `F1` |

Dos filas iguales por un solo movimiento.

---

## 11. Resumen de observaciones (comportamiento)

Detalle y casos de prueba en [statement-v2.md](statement-v2.md), sección 4.

| # | Observación | Dónde | Efecto |
|---|---|---|---|
| 1 | Interval join sobre `$rowtime`, sin `GROUP BY` | `matched` | **Resuelve el error de despliegue** y el estado infinito (verificar con `EXPLAIN`) |
| 2 | Una fila por par orden-movimiento | `matched` | Varias filas por orden |
| 3 | Mensajes repetidos de la orden con ventanas superpuestas | `matched` | El mismo movimiento se cuenta varias veces |
| 4 | El extorno no anula; se detecta por glosa exacta y solo en crédito | `matched` | Orden con extorno sale `Aceptado` dos veces |
| 5 | Ventana medida por publicación en Kafka | `tupi_ranked`, `core_final` | Riesgo con la carga por archivos del core |
| 6 | La ventana solo mira hacia adelante | `matched` | Movimiento publicado antes que la orden no cuenta |
| 7 | Órdenes sin match dependen del watermark | `matched` | Salen con retraso; los movimientos tardíos se descartan |
| 8 | `DEEMED` pasa a `PENDING` | `tupi_final` | Aparecen `F0` y `F2` |
| 9 | `termId` se reemplaza por su segunda parte | `tupi_ranked` | `TUPIREG` y el formato anterior pasan, con `termId` vacío |
| 10 | Filtro `operationUser LIKE '5V%'` | `core_final` | Movimientos de otros usuarios no cuentan |
| 11 | `orderStatusIdentifier` cambia de vocabulario | `SELECT` final | `COMPLETED` → `ACCEPTED`, `DEEMED` → `PENDING` |
| 12 | Igualdad de `movementDate` | `matched` | Cruces de medianoche no hacen match |

Las observaciones 2 a 12 son de lógica de negocio: las valida el equipo owner del statement.

---

## 12. Evaluación técnica

Aparte del comportamiento de negocio: lo que se puede mejorar en el código y en la configuración del statement.

### 12.1 Prioridad alta: errores silenciosos

| # | Tema | Problema | Recomendación |
|---|---|---|---|
| 1 | Offset de arranque | Por defecto lee desde `earliest-offset`: al desplegar concilia **todo el histórico** y lo publica en el destino | Definir `sql.tables.scan.startup.mode` en las `properties` del YAML (por ejemplo `latest-offset` o un `timestamp`) |
| 2 | Watermark de `$rowtime` | Tolera 180 ms de desorden por partición. Si el productor del core fija el timestamp del record con la hora de la operación (carga por archivos), los movimientos llegan desordenados y se descartan como tardíos, sin error | Confirmar `message.timestamp.type` del tópico y si el productor fija el timestamp. Si hay desorden real, declarar un watermark con más tolerancia en el DDL de la tabla origen |
| 3 | Claves del join sin normalizar | Aplica `TRIM` a `operationType`, `operationReference` y `operationUser`, pero no a `operationNumber` ni a `movementDate`. Un core de archivos de ancho fijo suele traer espacios o ceros a la izquierda | Normalizar igual en los dos lados (`TRIM`, y si aplica `LTRIM(x, '0')`). Verificar con datos reales que `movementDate` usa el mismo formato en ambos tópicos |
| 4 | Schema desactualizado | El schema compartido no tiene `movementDate`/`movementTime` de primer nivel en la orden, pero la tabla real sí | Pedir `SHOW CREATE TABLE` de las tres tablas y revisar contra eso |

### 12.2 Prioridad media: legibilidad y mantenimiento

| # | Tema | Problema | Recomendación |
|---|---|---|---|
| 5 | CTEs | `tupi_ranked` no rankea. `tupi_final` solo agrega un `CASE`; `matched` y el `SELECT` final podrían ser uno | Dos CTEs (orden, core) y el join con el resultado. Nombres que digan lo que hacen |
| 6 | Expresiones repetidas | `UPPER(TRIM(SPLIT(termId, '\|')[1]))` aparece tres veces | Calcularlo una vez (`termFlag`, `termValue`). Considerar `SPLIT_INDEX(termId, '\|', 0)`, más antigua y probada (base 0) |
| 7 | Código muerto | `movementAmount` (los dos lados), `movementTime`, `tbr`, `termId` del core. `CAST(amountValue AS DOUBLE)` sobre un `double` | Quitarlos. Si se va a comparar montos: `DECIMAL(18,2)`, no `DOUBLE`, y cuidado con `REPLACE(',', '.')` y el separador de miles (`1.234,56`) |
| 8 | Normalización inconsistente | `UPPER(orderStatusIdentifier)` en el `CASE` después de un `IN` que distingue mayúsculas | Normalizar en los dos lugares o en ninguno |
| 9 | `CONCAT` con `NULL` | `operationType` nulo + extorno = `NULL` | `CONCAT(COALESCE(p.operationType, ''), 'E')` |
| 10 | `ELSE 'F1'` | Mezcla casos que cuadran con cualquier combinación imprevista | Listar los cinco casos y dejar un `ELSE` que delate el problema |
| 11 | Estilo | Valores en dos idiomas (`ACCEPTED` / `Aceptado`), `'Rechazado / no encontrado'` como contrato, un tab mezclado con espacios, sin comentarios sobre las reglas (`5V%`, 10 min, formato de `termId`) | Códigos estables para el consumidor; comentar las reglas de negocio en el SQL |

### 12.3 Operación

| # | Tema | Recomendación |
|---|---|---|
| 12 | Latencia de las órdenes sin match | 10 min de ventana + espera del watermark + hasta 5 min de inactividad. Si importa, fijar `sql.tables.scan.idle-timeout` |
| 13 | Destino sin key | Las filas se reparten entre particiones sin clave: varias filas de una misma orden no tienen orden garantizado para el consumidor. Se conecta con la decisión append / upsert pendiente |
| 14 | Tópico `-encrypted` | Confirmar que `operationNumber`, `movementDate`, `operationUser` y `operationReference` no están cifrados a nivel de campo; si lo están, el join compara texto cifrado |
| 15 | Antes del PR | `EXPLAIN INSERT INTO …` con `StreamIntervalJoin` y `Changelog mode: append` en el sink (sección 9). `statement-name` nuevo para esta versión |

Ejemplo de `properties` en el YAML del statement con los puntos 1 y 12 (valores a definir por el equipo):

```yaml
properties:
  sql.tables.scan.startup.mode: "latest-offset"
  sql.tables.scan.idle-timeout: "30s"
```

---

## 13. Glosario

Términos nuevos o con otro peso en esta versión. El resto está en el glosario de la [versión 1](reconciliacion-statement-explicado.md#12-glosario).

| Término | Significado |
|---|---|
| `$rowtime` | Columna de sistema de Confluent: timestamp del record Kafka, con watermark por defecto |
| Atributo de tiempo | Columna de tiempo con watermark. Se conserva al renombrarla con `AS`, se pierde al aplicarle una función |
| Watermark | Estimación de Flink de hasta qué momento ya llegaron todos los eventos. En Confluent, por partición, con 180 ms de tolerancia por defecto |
| Dato tardío | Fila cuyo tiempo está detrás del watermark. Ventanas e interval joins la descartan |
| Idleness | Marcar como inactiva una partición sin mensajes para que no frene el watermark (`sql.tables.scan.idle-timeout`) |
| Interval join | Join con un rango de tiempo acotado sobre atributos de tiempo. Solo inserta, limpia el estado solo |
| Ventana por fila | La ventana de un interval join: cada fila abre la suya, y se superponen |
| `StreamIntervalJoin` / `StreamJoin` | Nombres de los operadores en `EXPLAIN`: interval join / join normal |
| `SPLIT` / `SPLIT_INDEX` | Partir un string: `SPLIT` devuelve un arreglo (índice desde 1), `SPLIT_INDEX` devuelve una parte (índice desde 0) |
| `scan.startup.mode` | Desde qué offset lee una tabla. En Confluent, `earliest-offset` por defecto |
