# Error en el statement de conciliación: sink append-only con un resultado que se actualiza

Entorno: **Confluent Cloud for Apache Flink** (compute pool serverless) leyendo y escribiendo en un **cluster Kafka Dedicated** (`bcp_desa.AZURE_EU2_DESA_KAFKA01`).

## 1. El error

```text
Table sink 'bcp_desa.AZURE_EU2_DESA_KAFKA01.azc-apti-online-account-reconciliation'
does not support consuming update and delete changes.
Use a table with a retract changelog mode, or with a PRIMARY KEY and an upsert changelog mode,
or change the query so that it only produces inserts.
Produced by node: GroupAggregate(groupBy=[operationNumber, operationType, ..., tupiStatus],
  select=[..., MAX($f16) AS coreFound, MAX($f17) AS coreHasReversal, MAX($f18) AS coreHasNormal])
```

Flink lo detecta **al compilar el statement**, antes de leer un solo mensaje. No es un problema de datos, permisos, red ni capacidad del cluster.

## 2. Qué significa, en una frase

La consulta produce un resultado **que se va corrigiendo** a medida que llegan eventos, y el topic de destino solo sabe **agregar mensajes nuevos**: no tiene forma de decir "la fila que te mandé antes ya no vale".

## 3. Por qué la consulta produce correcciones

### 3.1 El `GROUP BY` sin ventana (el nodo que señala el error)

En streaming, un `GROUP BY` sin ventana de tiempo **nunca termina**: cada fila nueva puede cambiar el resultado de su grupo. Ejemplo con una orden:

| Momento | Qué llega | Qué emite Flink |
|---|---|---|
| t0 | Orden de pago en `azc-apti-payment-order`, aún sin movimiento en core | `+I` → `coreFound=0` → `Rechazado / no encontrado`, flag `F3` |
| t0 + 2 min | Movimiento en `azc-apsy-account-movements-encrypted` | `-D` (borra la versión sin match) y `+I` → `coreFound=1` → `Aceptado` |
| t0 + 5 min | Extorno del mismo movimiento | `-U` y `+U` → `coreHasNormal=1` y `coreHasReversal=1` → `Rechazado / no encontrado` |

`-U` y `+U` son "update before" y "update after": así Flink representa que una fila cambió. `-D` es un borrado. El paso de "sin match" a "con match" sale como `-D` y `+I` porque el `LEFT JOIN` borra primero la fila sin match y el grupo queda vacío un instante. El detalle está en [reconciliacion-statement-explicado.md](reconciliacion-statement-explicado.md), secciones 7 y 10.

### 3.2 El `LEFT JOIN` también produce correcciones

Un `LEFT JOIN` normal emite primero la orden con las columnas de core en `NULL`. Cuando llega el movimiento, retracta esa fila y emite la combinada. Aunque se quitara el `GROUP BY`, el join seguiría produciendo correcciones.

### 3.3 El `BETWEEN ... INTERVAL '10' MINUTE` no es una ventana para Flink

```sql
AND c.event_time BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE
```

`event_time` sale de `TO_TIMESTAMP(CONCAT(...))` sobre strings, así que **no es un atributo de tiempo con watermark**. Para Flink es un filtro más sobre un join normal. Tiene dos consecuencias:

- Flink **nunca sabe cuándo terminó la ventana de 10 minutos**, así que una orden siempre puede recibir un movimiento nuevo y corregirse.
- **Guarda en estado todas las órdenes y todos los movimientos para siempre**, por si aparece un match. Aunque se arregle el error del sink, el estado crece sin límite si no se configura un TTL (sección 6).

## 4. Por qué el topic de destino no acepta correcciones

En Confluent Cloud, cada topic es una tabla de Flink. Su modo de cambios (`changelog.mode`) depende de cómo está definida:

| Tabla | `changelog.mode` | Acepta correcciones |
|---|---|---|
| Sin `PRIMARY KEY` (solo value schema, como `azc-apti-online-account-reconciliation`) | `append` | **No** |
| Con `PRIMARY KEY` (key schema) | `upsert` | Sí: la versión nueva reemplaza a la anterior por key |
| `retract` explícito | `retract` | Sí: los borrados viajan como mensajes marcados en un header |

El topic de conciliación solo tiene value schema, así que es `append`, y Flink rechaza escribir ahí un resultado que se actualiza.

**Que el cluster sea Dedicated no cambia nada de esto.** Flink corre en el compute pool, no en los brokers, y las reglas de changelog son las mismas en cualquier tipo de cluster. El tipo de cluster solo influye en la red (private networking) y en los límites de particiones del topic.

## 5. Cómo resolverlo

Antes hay que tomar una **decisión de negocio**, que **todavía no está resuelta** y le corresponde al **equipo owner del statement** (sección 8):

> ¿El consumidor de la conciliación puede recibir **correcciones** de una misma orden, o necesita **un único resultado final** por orden?

### Opción A: aceptar correcciones (sink upsert con key)

Es el cambio más chico en la consulta. Se usa un topic con clave primaria: cada orden tiene un key y la versión nueva reemplaza a la anterior.

```sql
CREATE TABLE `azc-apti-online-account-reconciliation-v2` (
  transactionId          STRING NOT NULL,
  amount                 ROW<...>,        -- mismas columnas y tipos que el topic actual
  payerReference         ROW<...>,
  payerAccountReference  ROW<...>,
  payeeReference         ROW<...>,
  payeeAccountReference  ROW<...>,
  transfer               ROW<...>,
  feeReference           ROW<...>,
  `transaction`          ROW<id STRING>,
  termId                 STRING,
  operationNumber        STRING,
  operationType          STRING,
  orderStatusIdentifier  STRING,
  reconciliationStatus   STRING,
  reconciliationFlag     STRING,
  PRIMARY KEY (transactionId) NOT ENFORCED
)
DISTRIBUTED BY HASH(transactionId) INTO 6 BUCKETS
WITH (
  'changelog.mode'        = 'upsert',
  'kafka.cleanup-policy'  = 'compact',
  'value.fields-include'  = 'all'
);
```

En el `INSERT`, agregar `transaction.id AS transactionId` como primera columna.

**`'value.fields-include' = 'all'`:** por defecto, en una tabla con key, la columna de la clave viaja solo en el key de Kafka. Con `all` también va dentro del value. El consumidor Quarkus lee solo el value, así que la necesita ahí para saber a qué orden corresponde cada versión.

**Por qué `transaction.id` y no `operationNumber`:** la clave primaria tiene que ser `NOT NULL`. `operationNumber` es nullable en `azc-apti-payment-order`, y `transaction.id` es obligatorio y único por transacción.

**`INTO 6 BUCKETS`** es el número de particiones del topic. Ajústalo a la convención de topics del cluster.

**Lo que implica:**
- **El consumidor** recibe varias versiones por orden (por ejemplo, primero "no encontrado" y luego "Aceptado"). Tiene que quedarse con la última por key. Con `compact`, Kafka termina conservando solo la última versión de cada key.
- **El topic actual no puede pasar a upsert** porque no tiene key schema. Hay que crear uno nuevo, o borrar y recrear el actual con el DDL de arriba, y coordinarlo con los consumidores.
- **El TTL de estado es obligatorio** (sección 6).
- Como la clave del sink (`transactionId`) no coincide con la clave del `GROUP BY` (todas las columnas de la orden), Flink puede agregar un operador interno, `SinkUpsertMaterializer`, que también guarda estado. El TTL lo cubre.

**Variante que no recomiendo:** `ALTER TABLE azc-apti-online-account-reconciliation SET ('changelog.mode' = 'retract');`. Funciona sin key, pero las retracciones llegan como mensajes normales, marcados solo en un header de Kafka. Un consumidor que no es Flink y no lee ese header va a tomar la orden "borrada" como una orden más y la va a contar dos veces.

### Opción B: un único resultado por orden (solo inserciones)

Se reescribe la consulta para que Flink sepa cuándo vence la ventana de 10 minutos. Así emite cada orden **una sola vez** y puede seguir escribiendo en el topic actual, append-only.

Ideas clave:

1. **Usar tiempos con watermark.** Lo directo es `$rowtime`, el timestamp del mensaje Kafka, que en Confluent Cloud ya tiene watermark por defecto. Si se necesita el tiempo de negocio (`movementDate` + `movementTime`), hay que declararlo en la tabla de origen como columna calculada con `WATERMARK`.
2. **Interval join** con esos tiempos. Un `LEFT` interval join emite la orden sin match **recién cuando vence la ventana**, y no la corrige después.
3. **Agregación con ventana** (window TVF) en lugar del `GROUP BY` sin ventana. Cada grupo se emite una vez, cuando la ventana cierra.

Esbozo con `$rowtime`. **No está probado**: es para mostrar la forma de la consulta.

```sql
INSERT INTO `azc-apti-online-account-reconciliation` ( ... mismas columnas ... )
WITH p AS (
    SELECT
        amount, payerReference, payerAccountReference, payeeReference, payeeAccountReference,
        transfer, feeReference, `transaction`, termId, operationNumber, operationType,
        transfer.movementDate AS movementDate,
        CASE UPPER(orderStatusIdentifier)
            WHEN 'COMPLETED' THEN 'ACCEPTED'
            WHEN 'REJECTED'  THEN 'REJECTED'
            WHEN 'DEEMED'    THEN 'DEEMED'
            ELSE 'PENDING'
        END AS tupiStatus,
        `$rowtime` AS p_rt
    FROM `azc-apti-payment-order`
    WHERE COALESCE(termId, '') <> 'TUPIREG'
      AND orderStatusIdentifier IN ('COMPLETED', 'REJECTED', 'DEEMED')
),
c AS (
    SELECT
        operationNumber,
        movementDate,
        CASE WHEN COALESCE(extorno, '0') = '1' THEN 1 ELSE 0 END AS isReversal,
        `$rowtime` AS c_rt
    FROM `azc-apsy-account-movements-encrypted`
),
joined AS (
    SELECT p.*, c.operationNumber AS c_operationNumber, c.isReversal
    FROM p
    LEFT JOIN c
      ON  p.operationNumber = c.operationNumber
      AND p.movementDate    = c.movementDate
      AND c.c_rt BETWEEN p.p_rt AND p.p_rt + INTERVAL '10' MINUTE
),
matched AS (
    SELECT
        window_start, window_end,
        `transaction`, amount, payerReference, payerAccountReference, payeeReference,
        payeeAccountReference, transfer, feeReference, termId, operationNumber,
        operationType, tupiStatus,
        MAX(CASE WHEN c_operationNumber IS NULL THEN 0 ELSE 1 END) AS coreFound,
        MAX(CASE WHEN isReversal = 1 THEN 1 ELSE 0 END)            AS coreHasReversal,
        MAX(CASE WHEN isReversal = 0 THEN 1 ELSE 0 END)            AS coreHasNormal
    FROM TABLE(TUMBLE(TABLE joined, DESCRIPTOR(p_rt), INTERVAL '1' MINUTE))
    GROUP BY
        window_start, window_end,
        `transaction`, amount, payerReference, payerAccountReference, payeeReference,
        payeeAccountReference, transfer, feeReference, termId, operationNumber,
        operationType, tupiStatus
)
SELECT ... -- mismo SELECT final con los CASE de reconciliationStatus y reconciliationFlag
FROM matched;
```

Todas las filas del join de una misma orden llevan el mismo `p_rt`, así que caen en la misma ventana de 1 minuto. La ventana se cierra cuando el watermark ya pasó los 10 minutos del interval join.

**Lo que implica:**
- **Latencia:** el resultado sale unos 10 minutos (más la demora del watermark) después de la orden.
- **`$rowtime` es el tiempo del mensaje en Kafka**, no el de la operación. Si los productores publican con retraso, el match de 10 minutos se mide sobre otro reloj. Si eso no es aceptable, hay que definir el watermark sobre el tiempo de negocio en las tablas de origen.
- **Topics con poco tráfico:** si un topic de origen o alguna de sus particiones no recibe mensajes, el watermark no avanza y la salida se frena. En este repo se mitiga con `sql.tables.scan.idle-timeout` en las `properties` del statement (hay un ejemplo con `"30s"` en los fixtures de `flink-statements`).
- El estado se limpia solo al cerrar las ventanas, sin TTL.
- Hay que reescribir y probar la consulta en desa con casos reales: orden con match, sin match, con extorno y con movimiento que llega a los 11 minutos.

### Comparación

| | Opción A: upsert | Opción B: interval join + ventana |
|---|---|---|
| Cambio en la consulta | Mínimo (agregar la key) | Reescritura |
| Topic de destino | Nuevo, con key y `compact` | El actual sirve |
| Resultados por orden | Varios (el último vale) | Uno solo |
| Latencia | Inmediata, con correcciones | ~10 min más el watermark |
| Estado | Requiere TTL | Se limpia solo |
| Consumidor | Debe manejar updates por key | Lee como hoy |

## 6. TTL de estado (obligatorio con la opción A)

Con joins normales y `GROUP BY` sin ventana, Flink guarda estado por cada key que vio. Si no se configura un TTL, **el estado no expira**: crece sin límite, los CFU del compute pool suben y el statement termina degradándose.

En el YAML del statement de este repo:

```yaml
properties:
  sql.state-ttl: "2 d"
```

O en el workspace: `SET 'sql.state-ttl' = '2 d';`

El valor tiene que cubrir la máxima demora con que puede llegar un movimiento de core respecto de su orden, con margen. Pasado el TTL, Flink olvida la orden: si después llega un movimiento, ya no la corrige.

## 7. Otras observaciones sobre la consulta

- **`movementDate` y `movementTime` sueltos en `tupi_ranked`:** el schema compartido de `azc-apti-payment-order` no tiene esas columnas en el primer nivel; solo existen dentro de `transfer`. La consulta compila, así que la tabla en ese entorno probablemente sí las tiene (versión de schema distinta o columna calculada). Conviene confirmarlo. Si no existen, hay que usar `transfer.movementDate` y `transfer.movementTime`, como ya hace el cálculo de `event_time`.
- **Columnas calculadas que no se usan:** `movementAmount` en ambos lados, `coreTbr` y `coreOperationType`. Se pueden quitar.
- **Nulos en la fecha u hora:** si cualquiera de los dos strings viene en `NULL`, `TO_TIMESTAMP` devuelve `NULL`, el `BETWEEN` da falso y la orden queda como "no encontrada" aunque el movimiento exista.
- **Lógica de negocio a validar** (detalle en [reconciliacion-statement-explicado.md](reconciliacion-statement-explicado.md), sección 11):
  - `ELSE 'PENDING'` nunca se cumple, porque el `WHERE` ya filtró los tres estados. Los flags `F0` y `F2` nunca se generan.
  - Una orden con solo un extorno en el core (sin movimiento normal) sale como `Aceptado`.
  - `F1` mezcla las órdenes que cuadran con las `DEEMED`.
  - `orderStatusIdentifier` sale con `ACCEPTED` en lugar de `COMPLETED`: el mismo campo tiene otros valores que en el topic de origen.
  - La igualdad de `movementDate` deja fuera los cruces de medianoche, y un movimiento registrado antes que la orden no hace match.
- **`TRY_CAST(REPLACE(movementAmount, ',', '.') AS DOUBLE)`:** para montos conviene `DECIMAL` en lugar de `DOUBLE`, por los errores de redondeo. Hoy no afecta porque el monto no se usa en el match.

## 8. Preguntas para el equipo owner del statement

Lo que se sabe hoy del consumidor: el topic `azc-apti-online-account-reconciliation` lo consume **un microservicio Java Quarkus** que deserializa con **Schema Registry y Avro** y **lee solo el value** (no el key). **No se sabe si está operativo.**

### 8.1 Decisión pendiente (bloquea todo lo demás)

> **¿El consumidor de la conciliación puede recibir correcciones de una misma orden, o necesita un único resultado final por orden?**

**Estado: sin resolver. Decide el equipo owner del statement**, de acuerdo con el equipo del microservicio Quarkus si es otro.

Opciones de respuesta:

| | Opción A: acepta correcciones | Opción B: un único resultado por orden |
|---|---|---|
| Qué recibe el Quarkus | Varios mensajes por orden con el mismo key (`transactionId`). El último es el vigente | Un solo mensaje por orden, como hoy |
| Cambios en el Quarkus | Hoy lee solo el value. Con `'value.fields-include' = 'all'` en el sink, `transactionId` viaja también dentro del value, así que **puede seguir leyendo solo el value**. Tiene que **guardar o procesar por `transactionId`**, reemplazando la versión anterior (upsert en su base o caché). **Tiene que ignorar los mensajes con value `null` (tombstones)**: el `LEFT JOIN` más el `GROUP BY` pueden emitir un borrado seguido de la versión nueva, y sin leer el key no puede saber a qué orden corresponde el borrado. Ignorarlo es seguro porque siempre llega después la versión nueva | Ninguno en la lectura |
| Lógica de negocio del Quarkus | No puede actuar en forma irreversible ante el primer mensaje: un "Rechazado / no encontrado" puede pasar a "Aceptado" minutos después | Puede actuar con el mensaje que recibe, porque ya es el resultado final |
| Topic | Nuevo (o recreado) con key, `upsert` y `compact`. El Quarkus tiene que apuntar al topic nuevo | El actual |
| Statement | Agregar la key y el TTL de estado (secciones 5 y 6) | Reescribir con interval join y ventana (sección 5, opción B) |
| Latencia | Inmediata, con correcciones posteriores | ~10 min después de la orden, más el watermark |

Cómo elegir:
- Si el Quarkus **notifica, bloquea, cobra o hace cualquier cosa irreversible** con el resultado → **opción B**.
- Si el Quarkus **solo guarda o muestra el estado** de la orden y puede sobrescribirlo → **opción A** es aceptable, con los cambios de la tabla.
- Si el Quarkus **no está operativo**, es el momento más barato para definir el contrato: no hay consumidores que migrar y se puede elegir sin restricciones.

### 8.2 Consumidor

1. **¿El microservicio Quarkus está operativo?** ¿En qué ambientes (desa, cert, prod) y desde cuándo?
2. **¿Qué hace con cada mensaje?** ¿Notifica, bloquea, cobra, actualiza un estado, solo registra? Define la opción (8.1).
3. **¿Cómo deserializa?** ~~¿Usa Schema Registry con Avro? ¿Lee solo el value o también el key?~~ **Respondido: Schema Registry con Avro, y lee solo el value.** Pendiente: ¿tolera mensajes con value `null`? Hoy probablemente no los recibe nunca, porque el topic es append-only.
4. **¿Es idempotente?** ¿Qué pasa si recibe dos veces la misma orden? Con la opción A va a pasar siempre; con la B puede pasar en un reinicio del statement.
5. **¿Hay otros consumidores del topic** además del Quarkus (conectores, Tableflow, otros statements)?
6. **¿Qué latencia es aceptable** entre la orden y el resultado de la conciliación?

### 8.3 Reglas del match

7. **¿Qué identifica una orden de forma única: `transaction.id`, `operationNumber` o la combinación?** ¿`operationNumber` puede venir nulo o repetirse entre días? Define la clave del sink.
8. **¿La ventana de 10 minutos se mide con la hora de negocio** (`movementDate` + `movementTime`) **o puede ser la hora en que el mensaje llegó a Kafka?** Define si se usa `$rowtime` o hay que declarar un watermark sobre el tiempo de negocio.
9. **¿El movimiento de core siempre llega después de la orden?** La condición actual solo busca entre la orden y 10 minutos después. Un movimiento que llega antes nunca hace match.
10. **¿Cuál es la demora máxima real entre la orden y su movimiento en core?** Medida en producción, no estimada. Define la ventana y el TTL de estado.
11. **¿Qué pasa con un movimiento que llega a los 11 minutos?** ¿La orden debe quedar "no encontrada" para siempre, o debería corregirse?
12. **¿Un extorno puede llegar mucho después del movimiento normal?** Si llega fuera de la ventana, la conciliación no lo ve.
13. **¿Puede haber más de un movimiento normal por orden?** Hoy se usa `MAX`, así que dos movimientos normales cuentan igual que uno.
14. **Los flags `F0` a `F4`: ¿la regla está documentada?** Hoy cualquier caso no cubierto cae en `F1` (`ELSE 'F1'`). ¿Es intencional o debería ser otro valor? `F0` y `F2` nunca se generan, porque `PENDING` es inalcanzable. ¿Debería existir un estado pendiente?
    - **¿Una orden con solo un extorno en el core debe salir como `Aceptado`?** Hoy sí.
    - **¿El destino debe llevar `ACCEPTED` o el valor original `COMPLETED` en `orderStatusIdentifier`?**

### 8.4 Datos y schemas

15. **¿De dónde salen `movementDate` y `movementTime` en `azc-apti-payment-order`?** En el schema compartido solo existen dentro de `transfer`. Pedir el resultado de `` SHOW CREATE TABLE `azc-apti-payment-order`; `` en el entorno donde corre.
16. **¿Los formatos de fecha y hora son siempre `ddMMyyyy` y `HH:mm:ss`, y en la misma zona horaria en los dos topics?** Un formato distinto deja `event_time` en `NULL` y la orden queda "no encontrada".
17. **¿`extorno` solo toma los valores `'0'` y `'1'`?** Cualquier otro valor cuenta como movimiento normal.
18. **¿Necesitan el monto en el match?** Hoy se calcula y no se usa. Si un día se usa, debería ser `DECIMAL`, no `DOUBLE`.

### 8.5 Operación

19. **¿Cuánto volumen diario tienen los dos topics de origen, y alguno tiene particiones sin tráfico por horas?** Lo primero dimensiona el estado; lo segundo define el `idle-timeout` si se va por la opción B.
20. **Al desplegar, ¿el statement debe procesar el histórico del topic o solo lo nuevo?** Con histórico, el primer arranque genera mucho estado y muchos resultados.
21. **¿Qué compute pool usan y con qué límite de CFU?** Un join y una agregación sin TTL van consumiendo CFU a medida que pasa el tiempo.

## 9. Siguiente paso

1. El equipo owner del statement responde la decisión 8.1, con las preguntas 1 a 4 del consumidor como apoyo.
2. Con las preguntas 8 y 10 se fija la ventana y el TTL de estado.
3. Con eso se arma el DDL (opción A) o la consulta final (opción B) y se prueba en desa con casos reales: orden con match, sin match, con extorno y con movimiento fuera de la ventana.
