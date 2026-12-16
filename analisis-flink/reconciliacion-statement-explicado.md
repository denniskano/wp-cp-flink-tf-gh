# El statement de conciliación, explicado parte por parte

Para quien sabe SQL pero no ha trabajado con Flink. Primero explica los conceptos de Flink que hacen falta (sección 1). Después recorre el statement de arriba abajo (secciones 2 a 8), muestra cómo se ejecuta (sección 9) y sigue una orden en el tiempo (sección 10). Al final hay un resumen de observaciones y un glosario.

El error de despliegue y sus soluciones están en [reconciliacion-sink-append-only.md](reconciliacion-sink-append-only.md).

Entorno: Confluent Cloud for Apache Flink, cluster Kafka Dedicated `AZURE_EU2_DESA_KAFKA01` en el environment `bcp_desa`.

---

## 0. Qué hace, en términos de negocio

Concilia **órdenes de pago** contra **movimientos de cuenta del core**:

- `azc-apti-payment-order`: órdenes de pago con su estado final (`COMPLETED`, `REJECTED`, `DEEMED`). En el código se les llama "TUPI".
- `azc-apsy-account-movements-encrypted`: movimientos de cuenta del core bancario (Systematics), que pueden ser normales o extornos.

Para cada orden busca movimientos del core con el mismo `operationNumber`, la misma fecha y una hora entre el momento de la orden y 10 minutos después. Con lo que encuentra calcula dos cosas:

- `reconciliationStatus`: `Aceptado` o `Rechazado / no encontrado`, según si el core tiene un movimiento válido.
- `reconciliationFlag`: un código `F0` a `F4` que cruza el estado de la orden con lo encontrado en el core.

El resultado se escribe en el topic `azc-apti-online-account-reconciliation`.

---

## 1. Lo que hay que saber de Flink antes de leer el statement

### 1.1 Un topic es una tabla

En Confluent Cloud, cada topic de Kafka aparece automáticamente como una tabla de Flink:

| Kafka / Confluent | Flink SQL |
|---|---|
| Environment (`bcp_desa`) | Catálogo |
| Cluster (`AZURE_EU2_DESA_KAFKA01`) | Base de datos |
| Topic (`azc-apti-payment-order`) | Tabla |
| Schema del value en Schema Registry | Columnas de la tabla |
| Schema del key (si existe) | Columnas de la clave primaria |

Por eso el error muestra el nombre completo `bcp_desa.AZURE_EU2_DESA_KAFKA01.azc-apti-online-account-reconciliation`. Dentro del statement basta el nombre del topic, porque el catálogo y la base de datos están configurados por defecto.

Los nombres llevan **backticks** (`` ` ``) porque tienen guiones, que no son válidos en un identificador SQL sin comillas.

### 1.2 Cómo se traducen los tipos Avro

| Avro | Flink SQL | Cómo se usa |
|---|---|---|
| `string` | `STRING NOT NULL` | Normal |
| `["null", "string"]` (unión con null) | `STRING` (nullable) | Puede ser `NULL` |
| `double` | `DOUBLE NOT NULL` | Normal |
| `record` | `ROW<campo1 TIPO, campo2 TIPO, ...>` | Se accede con punto: `amount.amountValue` |
| `array` | `ARRAY<...>` | Se accede por índice, empezando en 1 |

Por ejemplo, `transfer` es un `ROW<movementTime STRING, movementDate STRING, referenceId STRING>`, y `transfer.movementDate` lee un campo de adentro. La propiedad `avro.java.string` del schema es una indicación para el código Java generado; Flink la ignora.

### 1.3 La consulta no termina nunca

En una base de datos, un `INSERT INTO ... SELECT` lee lo que hay, escribe y termina. En Flink, el statement **queda corriendo para siempre**: procesa lo que ya está en los topics y después cada mensaje nuevo a medida que llega. Por eso se le dice **consulta continua**.

Consecuencia importante: Flink nunca "ve todos los datos". Un resultado calculado ahora puede cambiar cuando llegue un mensaje nuevo.

### 1.4 Changelog: cómo Flink comunica que un resultado cambió

Como los resultados pueden cambiar, Flink no produce solo filas: produce **cambios**. Hay cuatro tipos:

| Código | Nombre | Significado |
|---|---|---|
| `+I` | Insert | Fila nueva |
| `-U` | Update before | Esta versión de la fila ya no vale (antes de una actualización) |
| `+U` | Update after | Esta es la versión nueva de la fila |
| `-D` | Delete | Esta fila ya no existe |

Cada operación de la consulta recibe cambios y emite cambios. Un filtro o una proyección solo dejan pasar inserciones si les llegan inserciones. Un `GROUP BY` o un `LEFT JOIN` normal, en cambio, **generan** `-U`, `+U` y `-D` aunque solo reciban inserciones.

El topic de destino tiene que poder recibir el tipo de cambios que produce la consulta. Ese es el origen del error de despliegue.

### 1.5 Estado

Para hacer un join o un `GROUP BY` sobre datos que nunca terminan, Flink tiene que **recordar** lo que ya vio: las filas de cada lado del join y el acumulado de cada grupo. Eso es el **estado**. Vive en el compute pool, crece con la cantidad de keys distintas y, si no se configura un TTL (`sql.state-ttl`), no se borra nunca.

Las operaciones fila a fila (`WHERE`, `CASE`, `CAST`, funciones) no tienen estado.

### 1.6 Tiempo y watermarks

Flink tiene dos formas de tratar una columna de tiempo:

- **Columna común de tipo `TIMESTAMP`:** un dato más. Se puede comparar y sumarle intervalos, pero Flink no la usa para saber "qué hora es" en el stream.
- **Atributo de tiempo con watermark:** una columna que Flink sigue para estimar hasta qué momento ya llegaron todos los datos. El watermark es esa estimación ("ya no van a llegar eventos anteriores a las 10:05"). Con eso Flink puede **cerrar ventanas** y **borrar estado** viejo.

En Confluent Cloud cada tabla trae una columna de sistema `$rowtime`, que es el timestamp del mensaje en Kafka, con un watermark ya configurado.

**En este statement, `event_time` es una columna común**, calculada con `TO_TIMESTAMP` a partir de strings. Por eso el `BETWEEN ... INTERVAL '10' MINUTE` no funciona como una ventana: Flink no puede saber cuándo terminaron los 10 minutos (sección 6.3).

### 1.7 Los `WITH` (CTE) no se materializan

Igual que en muchas bases de datos, cada CTE es solo un nombre para una subconsulta. Flink junta todo en un único plan de ejecución, sin tablas intermedias. Separar en CTEs ayuda a leer, pero no cambia cómo se ejecuta.

---

## 2. Estructura general

```sql
INSERT INTO `azc-apti-online-account-reconciliation` ( ...14 columnas... )
WITH tupi_ranked AS (...),   -- órdenes de pago filtradas + event_time
     tupi_final  AS (...),   -- + tupiStatus (estado normalizado)
     core_final  AS (...),   -- movimientos del core + event_time + isReversal
     matched     AS (...)    -- LEFT JOIN orden-movimientos + GROUP BY + flags del core
SELECT ... FROM matched m;   -- reconciliationStatus y reconciliationFlag
```

```mermaid
flowchart LR
    PO["azc-apti-payment-order"] --> TR["tupi_ranked<br/>filtro + event_time"]
    TR --> TF["tupi_final<br/>tupiStatus"]
    MV["azc-apsy-account-movements-encrypted"] --> CF["core_final<br/>event_time + isReversal"]
    TF --> M["matched<br/>LEFT JOIN + GROUP BY"]
    CF --> M
    M --> S["SELECT final<br/>status + flag"]
    S --> OUT["azc-apti-online-account-reconciliation"]
```

---

## 3. `INSERT INTO` con lista de columnas

```sql
INSERT INTO `azc-apti-online-account-reconciliation` (
    amount, payerReference, payerAccountReference, payeeReference, payeeAccountReference,
    transfer, feeReference, transaction, termId, operationNumber, operationType,
    orderStatusIdentifier, reconciliationStatus, reconciliationFlag
)
```

- Igual que en SQL estándar: las columnas del `SELECT` final se asignan **por posición** a esta lista, no por nombre.
- Los tipos tienen que ser compatibles con los del topic. Por ejemplo, `amount` tiene que ser un `ROW` con la misma estructura que el record Avro `Amount` del destino. Funciona porque se copia tal cual desde la orden de pago, que tiene el mismo schema.
- Las columnas `NOT NULL` del destino (`orderStatusIdentifier`, `reconciliationStatus`, `reconciliationFlag`) no pueden recibir `NULL`. Acá siempre salen de un `CASE` con `ELSE`, así que nunca son nulas.
- Este es el único `INSERT` del statement: un statement de Flink es un job que corre de forma independiente.

---

## 4. `tupi_ranked`: órdenes de pago filtradas

```sql
tupi_ranked AS (
    SELECT
        CAST(amount.amountValue AS DOUBLE) AS movementAmount,
        movementDate,
        movementTime,
        amount, payerReference, payerAccountReference, payeeReference, payeeAccountReference,
        transfer, feeReference, transaction, termId, operationNumber, operationType,
        orderStatusIdentifier,
        TO_TIMESTAMP(CONCAT(transfer.movementDate, ' ', transfer.movementTime),
                     'ddMMyyyy HH:mm:ss') AS event_time
    FROM `azc-apti-payment-order`
    WHERE COALESCE(termId, '') <> 'TUPIREG'
      AND orderStatusIdentifier IN ('COMPLETED','REJECTED','DEEMED')
)
```

Esta parte no tiene estado: Flink la aplica a cada mensaje y sigue.

**`FROM `azc-apti-payment-order``**: lee el topic desde el offset inicial configurado para el statement (por defecto, el principio) y después cada mensaje nuevo.

**`CAST(amount.amountValue AS DOUBLE) AS movementAmount`**: lee el campo `amountValue` dentro del `ROW` `amount`. Ya es `DOUBLE` en Avro, así que el `CAST` no cambia nada. `movementAmount` no se usa más adelante.

**`movementDate`, `movementTime`**: se leen como columnas de primer nivel. En el schema compartido esos campos existen solo dentro de `transfer`. Si la consulta compila en ese entorno, la tabla tiene esas columnas por otra vía: otra versión del schema o columnas calculadas. Más abajo se usan para el join (`p.movementDate = c.movementDate`) y el `GROUP BY`.

**`CONCAT(a, ' ', b)`**: concatena strings. En Flink **devuelve `NULL` si cualquier argumento es `NULL`**. Si la orden no trae fecha u hora, el resultado completo es `NULL`.

**`TO_TIMESTAMP(texto, formato)`**: convierte un string en `TIMESTAMP(3)` (precisión de milisegundos) con el patrón de formato de Java:
- `dd`: día con dos dígitos; `MM`: mes (mayúsculas: `mm` serían minutos); `yyyy`: año.
- `HH`: hora de 0 a 23; `mm`: minutos; `ss`: segundos.
- Ejemplo: `'25112026 14:03:07'` da `2026-11-25 14:03:07.000`.
- Si el texto es `NULL` o no respeta el formato, devuelve `NULL` y no falla el statement. La orden igual pasa, pero con `event_time` nulo.
- El resultado es un timestamp **sin zona horaria**. Se compara tal cual con el del core, así que los dos topics tienen que usar la misma zona horaria.

**`WHERE COALESCE(termId, '') <> 'TUPIREG'`**: descarta las órdenes del terminal `TUPIREG`. El `COALESCE` es necesario por la lógica de tres valores de SQL: `NULL <> 'TUPIREG'` da `UNKNOWN`, no `TRUE`, y el `WHERE` descartaría las órdenes sin terminal. Con `COALESCE`, un `termId` nulo se compara como `''` y la orden pasa.

**`orderStatusIdentifier IN ('COMPLETED','REJECTED','DEEMED')`**: solo pasan las órdenes en un estado final. La comparación distingue mayúsculas: `'completed'` no pasaría.

El nombre `tupi_ranked` sugiere un ranking (por ejemplo, `ROW_NUMBER()` para quedarse con la última versión de cada orden), pero no hay ninguno. Si llegan dos mensajes de la misma orden, ambos pasan (sección 7.4).

---

## 5. `tupi_final`: estado normalizado de la orden

```sql
tupi_final AS (
    SELECT ...todas las columnas de tupi_ranked...,
        CASE
            WHEN UPPER(orderStatusIdentifier) IN ('COMPLETED') THEN 'ACCEPTED'
            WHEN UPPER(orderStatusIdentifier) IN ('REJECTED')  THEN 'REJECTED'
            WHEN UPPER(orderStatusIdentifier) IN ('DEEMED')    THEN 'DEEMED'
            ELSE 'PENDING'
        END AS tupiStatus
    FROM tupi_ranked
)
```

Sin estado. Traduce el estado de la orden a un vocabulario propio:

| `orderStatusIdentifier` | `tupiStatus` |
|---|---|
| `COMPLETED` | `ACCEPTED` |
| `REJECTED` | `REJECTED` |
| `DEEMED` | `DEEMED` |
| Cualquier otro | `PENDING` |

**`UPPER(...)`** pasa el texto a mayúsculas para comparar sin distinguir mayúsculas. Acá no cambia nada, porque el `WHERE` anterior ya dejó pasar solo esos tres valores exactos en mayúsculas.

**El `ELSE 'PENDING'` nunca se cumple.** Ninguna orden que llegue a este punto puede tener otro estado. Esto importa en la sección 8: los flags `F0` y `F2` dependen de `PENDING`, así que **nunca se generan**.

---

## 6. `core_final`: movimientos del core

```sql
core_final AS (
    SELECT
        operationNumber,
        tbr,
        operationType,
        TRY_CAST(REPLACE(movementAmount, ',', '.') AS DOUBLE) AS movementAmount,
        termId,
        movementDate,
        TO_TIMESTAMP(CONCAT(movementDate, ' ', movementTime), 'ddMMyyyy HH:mm:ss') AS event_time,
        CASE WHEN COALESCE(extorno, '0') = '1' THEN 1 ELSE 0 END AS isReversal
    FROM `azc-apsy-account-movements-encrypted`
)
```

Sin estado y sin `WHERE`: pasan **todos** los movimientos del core, de cualquier tipo de transacción.

**`REPLACE(texto, ',', '.')`**: cambia la coma decimal por punto (`'150,25'` pasa a `'150.25'`).

**`TRY_CAST(x AS DOUBLE)`**: igual que `CAST`, pero si la conversión falla **devuelve `NULL` en lugar de detener el statement**. Con `CAST`, un solo monto mal formado haría fallar todo el job. `movementAmount` tampoco se usa más adelante.

**`event_time`**: misma lógica que en la orden. En este topic `movementDate` y `movementTime` son obligatorios en Avro, pero pueden venir vacíos o con otro formato; en ese caso `event_time` queda `NULL`.

**`CASE WHEN COALESCE(extorno, '0') = '1' THEN 1 ELSE 0 END AS isReversal`**: convierte el flag de extorno en un entero 1/0. Solo `'1'` cuenta como extorno; cualquier otro valor (`'0'`, `'S'`, `''`) cuenta como movimiento normal. `extorno` es obligatorio en el schema, así que el `COALESCE` es solo una precaución.

**`tbr`** (valor CARU) y **`operationType`** se leen y más abajo se agregan como `coreTbr` y `coreOperationType`, pero no llegan al resultado.

---

## 7. `matched`: el join y la agregación (el corazón del statement)

```sql
matched AS (
    SELECT
        p.amount, p.payerReference, ..., p.event_time, p.tupiStatus,
        MAX(CASE WHEN c.operationNumber IS NULL THEN 0 ELSE 1 END) AS coreFound,
        MAX(CASE WHEN c.isReversal = 1 THEN 1 ELSE 0 END)          AS coreHasReversal,
        MAX(CASE WHEN c.isReversal = 0 THEN 1 ELSE 0 END)          AS coreHasNormal,
        MAX(c.tbr)           AS coreTbr,
        MAX(c.operationType) AS coreOperationType
    FROM tupi_final p
    LEFT JOIN core_final c
           ON p.operationNumber = c.operationNumber
          AND p.movementDate    = c.movementDate
          AND c.event_time BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE
    GROUP BY p.operationNumber, p.operationType, p.payeeAccountReference, p.transfer,
             p.transaction, p.termId, p.movementDate, p.movementTime,
             p.orderStatusIdentifier, p.amount, p.payerReference, p.payeeReference,
             p.payerAccountReference, p.feeReference, p.event_time, p.tupiStatus
)
```

### 7.1 Qué calcula, como si fuera una base de datos

Para cada orden `p` busca los movimientos `c` que cumplan las tres condiciones. Como es `LEFT JOIN`, una orden sin movimientos igual aparece, con las columnas de `c` en `NULL`. Después agrupa por orden y resume sus movimientos en tres indicadores:

| Columna | Vale 1 si... |
|---|---|
| `coreFound` | Hay al menos un movimiento que cumple el join |
| `coreHasReversal` | Al menos uno de esos movimientos es un extorno |
| `coreHasNormal` | Al menos uno de esos movimientos es normal |

**El patrón `MAX(CASE WHEN condición THEN 1 ELSE 0 END)`** es un "¿existe alguno?" dentro de un `GROUP BY`: el `CASE` marca cada fila con 1 o 0 y el `MAX` da 1 si alguna fila del grupo tiene 1.

**`c.operationNumber IS NULL`** identifica la fila que agrega el `LEFT JOIN` cuando no hay match. En el topic del core `operationNumber` es obligatorio, así que un `NULL` ahí solo puede significar "sin match".

**Las condiciones `c.isReversal = 1` y `= 0`** dan `UNKNOWN` cuando `c` es nulo (sin match), y el `CASE` cae en `ELSE 0`. Una orden sin movimientos queda con los tres indicadores en 0.

### 7.2 Las condiciones del join

- **`p.operationNumber = c.operationNumber` y `p.movementDate = c.movementDate`** son igualdades. Flink las usa como **clave del join**: reparte los mensajes de los dos topics por esa clave, de modo que una orden y sus movimientos terminan en la misma tarea paralela. Las órdenes con `operationNumber` nulo nunca hacen match, porque en SQL `NULL = NULL` no es verdadero.
- **`c.event_time BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE`** no es una igualdad, así que no sirve para repartir. Flink la evalúa como un filtro adicional sobre cada par que ya coincide en la clave. Incluye los extremos y suma un intervalo a un timestamp.
- Si cualquiera de los dos `event_time` es `NULL`, el `BETWEEN` no se cumple y la orden queda sin match.
- El movimiento tiene que estar **entre la orden y 10 minutos después**. Un movimiento registrado antes que la orden, aunque sea por segundos, no cuenta.
- La igualdad de `movementDate` deja fuera los cruces de medianoche: una orden a las 23:55 y su movimiento a las 00:02 del día siguiente tienen fechas distintas y no hacen match, aunque estén dentro de los 10 minutos.

### 7.3 Cómo lo ejecuta Flink: un join normal (regular join)

Como `event_time` no es un atributo de tiempo (sección 1.6), Flink no puede usar un "interval join", que sabe cuándo vence una ventana. Usa un **join normal**:

1. **Guarda en estado cada orden y cada movimiento**, indexados por (`operationNumber`, `movementDate`). Para siempre, salvo que haya TTL.
2. Cuando llega una **orden**, la compara con los movimientos guardados con la misma clave y aplica el `BETWEEN`.
   - Si hay match, emite `+I` (orden + movimiento) por cada movimiento que cumpla.
   - Si no hay, emite `+I` (orden + `NULL`s), por ser `LEFT JOIN`.
3. Cuando llega un **movimiento**, lo compara con las órdenes guardadas con la misma clave.
   - Si una orden ya había salido sin match, **la corrige**: emite `-D` (orden + `NULL`s) y `+I` (orden + movimiento).
   - Si la orden ya tenía otro movimiento, solo emite `+I` (orden + movimiento nuevo).

El paso 3 es una fuente de correcciones: el `LEFT JOIN` normal no produce solo inserciones.

Como el orden de llegada entre topics no está garantizado, Flink no espera: emite enseguida y corrige después. Por eso guarda los dos lados del join en estado.

### 7.4 El `GROUP BY`: agregación sin ventana

El `GROUP BY` agrupa por **todas las columnas de la orden**, incluidos los `ROW` completos (`amount`, `transfer`, `transaction`, etc.). En la práctica, cada grupo es "una orden": todas las filas del join de esa orden caen en el mismo grupo.

Flink lo ejecuta como un **`GroupAggregate`** (el nodo que nombra el error):

- Guarda en estado el acumulado de cada grupo.
- Cada vez que le llega un cambio del join, recalcula el grupo y emite la corrección: `-U` de la versión anterior y `+U` de la nueva.
- Si recibe un `-D` y el grupo queda vacío (como cuando el join corrige la fila sin match), emite `-D` del grupo. Cuando llega el `+I` siguiente, vuelve a emitirlo como `+I`.
- **`MAX` con correcciones necesita más estado**: para poder "deshacer" un valor, Flink guarda todos los valores vistos en el grupo, no solo el máximo.

Efecto colateral: si llegan **dos mensajes idénticos** de la misma orden (por ejemplo, un reintento del productor), caen en el mismo grupo y salen como una sola fila. Si los dos mensajes difieren en cualquier columna, por ejemplo en `orderStatusIdentifier`, son grupos distintos y salen dos filas de resultado.

### 7.5 `coreTbr` y `coreOperationType`

Se calculan con `MAX` sobre strings (el mayor en orden alfabético), pero el `SELECT` final no los usa. Ocupan estado sin aportar al resultado.

---

## 8. `SELECT` final: estado y flag de conciliación

```sql
SELECT
    amount, payerReference, payerAccountReference, payeeReference, payeeAccountReference,
    transfer, feeReference, transaction, termId, operationNumber, operationType,
    m.tupiStatus AS orderStatusIdentifier,
    CASE ... END AS reconciliationStatus,
    CASE ... END AS reconciliationFlag
FROM matched m;
```

Sin estado: Flink aplica los `CASE` a cada cambio que sale del `GROUP BY` y lo reenvía con el **mismo tipo de cambio** (`+I`, `-U`, `+U`, `-D`). Por eso las correcciones llegan hasta el sink.

### 8.1 `orderStatusIdentifier` se reescribe

En el destino, la columna `orderStatusIdentifier` recibe `tupiStatus` (`ACCEPTED`, `REJECTED`, `DEEMED`), no el valor original de la orden (`COMPLETED`, `REJECTED`, `DEEMED`). El mismo nombre de campo tiene valores distintos en el topic de origen y en el de destino. Si el consumidor espera `COMPLETED`, no lo va a encontrar.

### 8.2 `reconciliationStatus`

```sql
CASE
   WHEN m.coreFound = 1 AND NOT (m.coreHasNormal = 1 AND m.coreHasReversal = 1)
   THEN 'Aceptado'
   ELSE 'Rechazado / no encontrado'
END
```

Para simplificar, llamemos **"core OK"** a `coreFound = 1 AND NOT (coreHasNormal = 1 AND coreHasReversal = 1)`: hay movimiento en el core y no está anulado por un extorno.

| Movimientos del core en la ventana | coreFound | coreHasNormal | coreHasReversal | core OK | `reconciliationStatus` |
|---|---|---|---|---|---|
| Ninguno | 0 | 0 | 0 | No | Rechazado / no encontrado |
| Solo normal(es) | 1 | 1 | 0 | Sí | Aceptado |
| Normal + extorno | 1 | 1 | 1 | No | Rechazado / no encontrado |
| **Solo extorno(s)** | 1 | 0 | 1 | **Sí** | **Aceptado** |

La última fila probablemente no es la intención: una orden con solo un extorno en el core (sin movimiento normal en la ventana) sale como `Aceptado`. Puede pasar si el movimiento normal quedó fuera de la ventana de 10 minutos o tiene otra fecha.

### 8.3 `reconciliationFlag`

```sql
CASE
    WHEN tupiStatus = 'PENDING'  AND NOT core_ok THEN 'F0'
    WHEN tupiStatus = 'DEEMED'                   THEN 'F1'
    WHEN tupiStatus = 'PENDING'  AND core_ok     THEN 'F2'
    WHEN tupiStatus = 'ACCEPTED' AND NOT core_ok THEN 'F3'
    WHEN tupiStatus = 'REJECTED' AND core_ok     THEN 'F4'
    ELSE 'F1'
END
```

(Escrito de forma abreviada: en el statement, `core_ok` es la expresión completa de la sección 8.2.)

Un `CASE` evalúa los `WHEN` en orden y se queda con el primero que se cumple. Con todas las combinaciones posibles:

| `tupiStatus` | core OK | Flag | Lectura |
|---|---|---|---|
| `ACCEPTED` | No | `F3` | La orden dice completada y el core no la tiene (o tiene extorno) → **descuadre** |
| `ACCEPTED` | Sí | `F1` (por `ELSE`) | Cuadra |
| `REJECTED` | Sí | `F4` | La orden dice rechazada y el core la tiene → **descuadre** |
| `REJECTED` | No | `F1` (por `ELSE`) | Cuadra |
| `DEEMED` | Cualquiera | `F1` | Orden "deemed", no se evalúa contra el core |
| `PENDING` | No | `F0` | **Nunca ocurre** (sección 5) |
| `PENDING` | Sí | `F2` | **Nunca ocurre** (sección 5) |

En la práctica el flag toma solo tres valores: `F3` y `F4` para los descuadres, y `F1` para todo lo demás. `F1` mezcla los casos que cuadran con las órdenes `DEEMED`, así que con el flag solo no se distingue entre ellos.

---

## 9. Cómo se ejecuta: el plan físico

Flink traduce la consulta a un grafo de operadores que corren en paralelo en el compute pool. Simplificado:

```mermaid
flowchart LR
    S1["Source<br/>payment-order"] --> C1["Calc<br/>WHERE + CASE + TO_TIMESTAMP"]
    S2["Source<br/>account-movements"] --> C2["Calc<br/>REPLACE + TRY_CAST + CASE"]
    C1 -- "hash por operationNumber, movementDate" --> J["Join (LEFT, regular)<br/>estado: órdenes + movimientos"]
    C2 -- "hash por operationNumber, movementDate" --> J
    J -- "hash por columnas del GROUP BY" --> A["GroupAggregate<br/>estado: acumulado por orden"]
    A --> C3["Calc<br/>reconciliationStatus + Flag"]
    C3 --> K["Sink<br/>online-account-reconciliation"]
```

| Operador | Parte del statement | Estado | Qué tipo de cambios emite |
|---|---|---|---|
| Source + Calc (orden) | `tupi_ranked`, `tupi_final` | No | Solo `+I` |
| Source + Calc (core) | `core_final` | No | Solo `+I` |
| Join | `LEFT JOIN` de `matched` | **Sí**: todas las órdenes y todos los movimientos | `+I` y `-D` (corrige la fila sin match) |
| GroupAggregate | `GROUP BY` de `matched` | **Sí**: acumulado y valores del `MAX` por orden | `+I`, `-U`, `+U`, `-D` |
| Calc final | `SELECT` final | No | Lo mismo que recibe |
| Sink | `INSERT INTO` | No | Tiene que aceptar `-U`, `+U`, `-D` → **falla** porque el topic es append-only |

"Hash por" significa que Flink redistribuye los mensajes entre las tareas paralelas según esas columnas, para que todo lo que tiene la misma clave termine en la misma tarea. Es el equivalente a un `shuffle` en un motor distribuido.

**Lo que crece sin límite:** el estado del Join (todas las órdenes y todos los movimientos, incluidos los movimientos del core que nunca van a coincidir con una orden) y el del GroupAggregate (una entrada por orden). Sin `sql.state-ttl`, nada de eso se borra.

---

## 10. Una orden en el tiempo

Orden `OP-123` del 25/11/2026 a las 14:00:00, con estado `COMPLETED`.

| Momento | Llega | Join emite | GroupAggregate emite | Resultado para el sink |
|---|---|---|---|---|
| 14:00:01 | Orden `OP-123` (`ACCEPTED`) | `+I` orden + `NULL`s | `+I` (coreFound=0) | `+I` → `Rechazado / no encontrado`, `F3` |
| 14:02:30 | Movimiento normal 14:02 | `-D` orden + `NULL`s<br/>`+I` orden + mov. normal | `-D` (grupo vacío)<br/>`+I` (coreFound=1, normal=1) | `-D` del anterior<br/>`+I` → `Aceptado`, `F1` |
| 14:06:10 | Extorno 14:06 | `+I` orden + extorno | `-U` (versión anterior)<br/>`+U` (normal=1, reversal=1) | `-U` → `Aceptado`, `F1`<br/>`+U` → `Rechazado / no encontrado`, `F3` |
| 14:15:00 | Otro movimiento 14:14 | Nada (fuera de los 10 min por el `BETWEEN`) | Nada | Nada |
| Días después | Otro movimiento con hora 14:05 del mismo día | `+I` (sigue en estado y cumple el `BETWEEN`) | `-U` / `+U` | Otra corrección |

Para una sola orden, el topic de destino recibiría tres resultados distintos en seis minutos. Además, sin TTL, la orden puede volver a cambiar días después si llega un movimiento tardío.

---

## 11. Resumen de observaciones

| # | Observación | Dónde | Efecto |
|---|---|---|---|
| 1 | `GROUP BY` sin ventana y `LEFT JOIN` normal producen correcciones | `matched` | El sink append-only rechaza el statement |
| 2 | `event_time` no es atributo de tiempo; el `BETWEEN` no cierra ventanas | `matched` | Estado sin límite; correcciones en cualquier momento |
| 3 | `ELSE 'PENDING'` es inalcanzable | `tupi_final` | `F0` y `F2` nunca se generan |
| 4 | "Solo extorno" sale como `Aceptado` | `SELECT` final | Posible falso positivo |
| 5 | `F1` mezcla casos que cuadran con órdenes `DEEMED` | `SELECT` final | El flag solo no los distingue |
| 6 | `orderStatusIdentifier` cambia de vocabulario (`COMPLETED` → `ACCEPTED`) | `SELECT` final | Mismo campo con valores distintos entre topics |
| 7 | Igualdad de `movementDate` en el join | `matched` | Cruces de medianoche no hacen match |
| 8 | El movimiento tiene que estar después de la orden | `matched` | Un movimiento registrado antes no hace match |
| 9 | `movementDate`/`movementTime` de primer nivel no están en el schema compartido | `tupi_ranked` | Confirmar con `SHOW CREATE TABLE` |
| 10 | Columnas que no se usan: `movementAmount` (los dos lados), `coreTbr`, `coreOperationType` | Varias | Estado y cálculo de más |
| 11 | `tupi_ranked` no hace ningún ranking | `tupi_ranked` | Nombre engañoso; mensajes repetidos que difieren generan varios resultados |
| 12 | Fechas u horas nulas o mal formadas dan `event_time` nulo | `tupi_ranked`, `core_final` | La orden queda "no encontrada" |

Las observaciones 3 a 8 son de lógica de negocio: hay que validarlas con el equipo owner del statement.

---

## 12. Glosario

| Término | Significado |
|---|---|
| Statement | Una consulta de Flink desplegada. Un `INSERT INTO` corre como un job continuo |
| Compute pool | Capacidad de cómputo de Flink en Confluent Cloud, medida en CFU. Es independiente del cluster Kafka |
| Consulta continua | Consulta que no termina: procesa los mensajes a medida que llegan |
| Changelog | Secuencia de cambios (`+I`, `-U`, `+U`, `-D`) que produce una consulta |
| `changelog.mode` | Qué tipos de cambio acepta una tabla: `append` (solo `+I`), `upsert` (por clave) o `retract` (todos) |
| Estado | Lo que Flink recuerda entre mensajes para hacer joins y agregaciones |
| `sql.state-ttl` | Tiempo tras el cual Flink borra el estado que no se usó |
| Watermark | Estimación de Flink de hasta qué momento ya llegaron todos los eventos |
| Atributo de tiempo | Columna de tiempo con watermark; permite ventanas e interval joins |
| `$rowtime` | Columna de sistema de Confluent con el timestamp del mensaje Kafka y watermark por defecto |
| Regular join | Join sin límite de tiempo; guarda los dos lados en estado |
| Interval join | Join con una ventana de tiempo sobre atributos de tiempo; Flink sabe cuándo vence y limpia el estado |
| GroupAggregate | Operador de un `GROUP BY` sin ventana; emite correcciones |
| Window TVF | `TUMBLE`, `HOP`, `CUMULATE`: agregaciones por ventanas de tiempo que emiten una vez al cerrar |
| Sink | La tabla o topic de destino del `INSERT INTO` |
| Tombstone | Mensaje Kafka con value `null`; en un topic upsert significa "borrar esta clave" |
