# Statement de conciliación: versión 2

Revisión de la segunda versión del statement que escribe en `azc-apti-online-account-reconciliation`.

Diagrama de esta versión: [statement-v2.drawio](statement-v2.drawio) / [statement-v2.png](statement-v2.png).

![Statement versión 2](statement-v2.png)

Documentos relacionados en esta carpeta:

- [caso-original.md](caso-original.md): versión 1, el error, los schemas y el primer correo.
- [reconciliacion-sink-append-only.md](reconciliacion-sink-append-only.md): por qué fallaba la versión 1.
- [reconciliacion-statement-explicado.md](reconciliacion-statement-explicado.md): explicación de la versión 1 y de los conceptos de Flink (changelog, estado, watermark, interval join).
- [statement-v2-explicado.md](statement-v2-explicado.md): esta versión explicada parte por parte, con la evaluación técnica.

Entorno: Confluent Cloud for Apache Flink, cluster Dedicated `AZURE_EU2_DESA_KAFKA01` (`bcp_desa`). El statement es del equipo de desarrollo; PEVE, como equipo de plataforma, diagnostica y apoya.

## Resumen

**Esta versión debería resolver el error de despliegue**, porque ahora la consulta solo produce inserciones. Hay que confirmarlo con `EXPLAIN` (sección 2). **Pero introduce problemas nuevos, sobre todo de lógica de negocio**:

- puede emitir más de una fila por orden;
- el extorno ya no anula la conciliación;
- la ventana de 10 minutos se mide por la hora de llegada a Kafka;
- las órdenes sin match dependen de que avance el watermark.

| Tema | Estado |
|---|---|
| Error de despliegue (sink append-only) | **Resuelto**, si el plan usa interval join (verificar con `EXPLAIN`) |
| Estado que crece sin límite | **Resuelto**: el interval join limpia el estado solo |
| Varias filas por orden | **Nuevo**: confirmar con el consumidor |
| El extorno ya no anula; se detecta por la glosa y solo en crédito | **Nuevo**: confirmar la regla de negocio |
| Ventana medida por llegada a Kafka | **Nuevo**: riesgo con la carga por archivos del core |
| Órdenes sin match dependen del watermark | **Nuevo**: configurar `idle-timeout` |
| `DEEMED` pasa a `PENDING` | **Nuevo**: confirmar |
| `TUPIREG` ya no se filtra si llega con el formato anterior | **Nuevo**: confirmar el formato de `termId` |

## 1. El statement (versión 2)

Copiado tal como se recibió (solo se quitaron espacios al final de las líneas).

```sql
INSERT INTO `azc-apti-online-account-reconciliation` (
        amount,
        payerReference,
        payerAccountReference,
        payeeReference,
        payeeAccountReference,
        transfer,
        feeReference,
        transaction,
        termId,
        operationNumber,
        operationType,
        orderStatusIdentifier,
        reconciliationStatus,
        reconciliationFlag
    )
    WITH tupi_ranked AS (
        SELECT
            CAST(amount.amountValue AS DOUBLE) AS movementAmount,
            movementDate,
            movementTime,
            amount,
            payerReference,
            payerAccountReference,
            payeeReference,
            payeeAccountReference,
            transfer,
            feeReference,
            transaction,
            CASE
                WHEN UPPER(TRIM(SPLIT(termId, '|')[1])) = 'FALSE'
                    THEN COALESCE(TRIM(SPLIT(termId, '|')[2]), '')
                ELSE ''
            END AS termId,
            operationNumber,
            operationType,
            orderStatusIdentifier,
            $rowtime AS event_time
        FROM `azc-apti-payment-order`
        WHERE
            COALESCE(UPPER(TRIM(SPLIT(termId, '|')[1])), 'FALSE') <> 'TRUE'
            AND orderStatusIdentifier IN (
                'COMPLETED',
                'REJECTED',
                'DEEMED'
            )
    ),
    tupi_final AS (
        SELECT
            movementAmount,
            movementDate,
            movementTime,
            amount,
            payerReference,
            payerAccountReference,
            payeeReference,
            payeeAccountReference,
            transfer,
            feeReference,
            transaction,
            termId,
            operationNumber,
            operationType,
            orderStatusIdentifier,
            event_time,
            CASE
                WHEN UPPER(orderStatusIdentifier) = 'COMPLETED'
                    THEN 'ACCEPTED'
                WHEN UPPER(orderStatusIdentifier) = 'REJECTED'
                    THEN 'REJECTED'
                ELSE 'PENDING'
            END AS tupiStatus
        FROM tupi_ranked
    ),
    core_final AS (
        SELECT
            operationNumber,
            tbr,
            operationType,
            operationReference,
            TRY_CAST(
                REPLACE(movementAmount, ',', '.')
                AS DOUBLE
            ) AS movementAmount,
            termId,
            movementDate,
            $rowtime AS event_time
        FROM `azc-apsy-account-movements-encrypted`
        WHERE TRIM(operationUser) LIKE '5V%'
    ),
    matched AS (
        SELECT
            p.amount,
            p.payerReference,
            p.payerAccountReference,
            p.payeeReference,
            p.payeeAccountReference,
            p.transfer,
            p.feeReference,
            p.transaction,
            p.termId,
            p.operationNumber,
            CASE
            WHEN UPPER(TRIM(c.operationType)) = 'C'
             AND UPPER(TRIM(c.operationReference)) = 'EXTORNO'
            THEN CONCAT(p.operationType, 'E')
             ELSE p.operationType
            END AS operationType,
            p.orderStatusIdentifier,
            p.event_time,
            p.tupiStatus,
            CASE
                WHEN c.operationNumber IS NOT NULL
                    THEN 1
                ELSE 0
            END AS coreFound
        FROM tupi_final p
        LEFT JOIN core_final c
            ON p.operationNumber = c.operationNumber
            AND p.movementDate = c.movementDate
            AND c.event_time BETWEEN p.event_time
                                 AND p.event_time + INTERVAL '10' MINUTE
    )
    SELECT
        m.amount,
        m.payerReference,
        m.payerAccountReference,
        m.payeeReference,
        m.payeeAccountReference,
        m.transfer,
        m.feeReference,
        m.transaction,
        m.termId,
        m.operationNumber,
        m.operationType,
        m.tupiStatus AS orderStatusIdentifier,
        CASE
            WHEN m.coreFound = 1
                THEN 'Aceptado'
            ELSE 'Rechazado / no encontrado'
        END AS reconciliationStatus,
        CASE
    	    WHEN m.tupiStatus = 'PENDING' AND m.coreFound = 0 THEN 'F0'
            WHEN m.tupiStatus = 'PENDING' AND m.coreFound = 1 THEN 'F2'
            WHEN m.tupiStatus = 'ACCEPTED' AND m.coreFound = 0 THEN 'F3'
            WHEN m.tupiStatus = 'REJECTED' AND m.coreFound = 1 THEN 'F4'
            ELSE 'F1'
        END AS reconciliationFlag
    FROM matched m;
```

## 2. Por qué ya no debería aparecer el error

Hay dos cambios que hacen que la consulta produzca **solo inserciones** (`+I`), que es lo único que acepta el topic destino sin key:

1. **Se quitó el** `GROUP BY`**.** Era el operador que generaba las correcciones (`-U`, `+U`, `-D`).
2. `event_time` **ahora es** `$rowtime` **en los dos lados.** `$rowtime` es el timestamp del mensaje en Kafka, y en Confluent Cloud es un atributo de tiempo con watermark. Con las igualdades más el `BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE`, Flink puede ejecutar el join como un **interval join** en lugar de un join normal. Un `LEFT` interval join no corrige resultados:
   - si hay un movimiento dentro de la ventana, emite `+I` (orden + movimiento) apenas llega;
   - si no hay ninguno, emite `+I` (orden + `NULL`s) **recién cuando el watermark pasa los 10 minutos**;
   - al cerrar la ventana borra la orden del estado, así que **ya no hace falta TTL** para el join.

**Cómo confirmarlo:** si Flink no reconociera el interval join, usaría un join normal, que también corrige filas (`-D` y `+I`). En ese caso el mismo error volvería a aparecer. Al ejecutar `EXPLAIN` del statement, en el plan tiene que aparecer `StreamIntervalJoin`, no `StreamJoin`.

**Otro punto de compilación:** `SPLIT(texto, '|')` devuelve un arreglo y es una función relativamente nueva en Flink. Si Confluent la rechaza, la alternativa es `SPLIT_INDEX(termId, '|', 0)`, que empieza a contar desde 0. Los arreglos de Flink, en cambio, empiezan en 1, como `SPLIT(...)[1]`. Un índice fuera de rango devuelve `NULL`.

## 3. Qué cambió respecto a la versión 1

| Tema | Versión 1 | Versión 2 |
|---|---|---|
| Tiempo para la ventana | `TO_TIMESTAMP(fecha + hora)` del negocio | `$rowtime`: hora en que el mensaje llegó a Kafka |
| Tipo de join | Join normal (corrige resultados) | Interval join (solo inserta) |
| Agregación | `GROUP BY` por orden con `MAX(...)` | Ninguna: una fila por cada par orden-movimiento |
| Filtro de órdenes | `termId <> 'TUPIREG'` | Primera parte de `termId` (antes del `\|`) distinta de `TRUE` |
| `termId` en el resultado | Original | Segunda parte si la primera es `FALSE`; si no, vacío |
| Filtro de movimientos | Ninguno | `operationUser` empieza con `5V` |
| `DEEMED` | `tupiStatus = 'DEEMED'` | Cae en `ELSE` → `'PENDING'` |
| Extorno | Campo `extorno = '1'` anula el match | `operationType = 'C'` y glosa `'EXTORNO'` → agrega `E` a `operationType` |
| `reconciliationStatus` | `Aceptado` solo si hay movimiento sin extorno | `Aceptado` si hay cualquier movimiento |

## 4. Problemas nuevos

### 4.1 Puede salir más de una fila por orden (el más importante)

Sin el `GROUP BY`, el interval join emite **una fila por cada movimiento** que cumple la condición. Si una orden tiene dos movimientos del core en la ventana (por ejemplo, el movimiento normal y su extorno, o un cargo y un abono con el mismo `operationNumber`), al topic destino llegan **dos filas de la misma orden**:

| Movimientos en la ventana | Filas en el destino |
|---|---|
| Ninguno | 1: `Rechazado / no encontrado` (tras unos 10 minutos) |
| Uno normal | 1: `Aceptado` |
| Normal + extorno | **2**: `Aceptado` con `operationType` X, y `Aceptado` con `operationType` XE |
| Dos normales | **2** filas `Aceptado` iguales |

El consumidor (el microservicio Quarkus) lee solo el value y no tiene key para agruparlas, así que las va a procesar como órdenes separadas.

También pasa lo contrario: si el topic de órdenes trae la misma orden dos veces (un reintento del productor o un cambio de estado), salen dos resultados. En la versión 1, el `GROUP BY` juntaba los mensajes idénticos.

### 4.2 El extorno ya no anula la conciliación

En la versión 1, una orden con movimiento normal y extorno salía `Rechazado / no encontrado`. Ahora sale `Aceptado` **dos veces**, y lo único que distingue al extorno es la `E` al final de `operationType`. Además:

- **El extorno se detecta por la glosa** (`operationReference = 'EXTORNO'`), un texto libre, y no por el campo `extorno` que existe en el schema. Si la glosa trae otro texto ("EXT. PAGO", "Extorno de…"), no se detecta.
- **Solo cuenta si el movimiento es de crédito** (`operationType = 'C'`). Un extorno de débito no se marca.
- **Si** `operationType` **de la orden es** `NULL`, `CONCAT` devuelve `NULL` y la fila sale sin tipo.

### 4.3 La ventana ahora mide la llegada a Kafka, no la operación

`$rowtime` es el timestamp del mensaje en Kafka. La regla pasa a ser "el movimiento **se publicó** dentro de los 10 minutos siguientes a la publicación de la orden". Eso tiene dos riesgos:

- **El topic del core parece alimentarse por archivos.** El campo `fileName` dice `IMMEM01 / STMEM01`. Si esos movimientos se publican en lotes con más de 10 minutos de demora, las órdenes van a salir como "no encontrado" aunque el movimiento exista.
- **Si el movimiento se publica antes que la orden**, aunque sea por un segundo, no hace match: la ventana solo mira hacia adelante.

### 4.4 Dependencia del watermark

Ahora el resultado depende de que avance el watermark de **los dos** topics:

- **Las órdenes sin match salen solo cuando el watermark pasa los 10 minutos.** Si el topic del core, o alguna de sus particiones, no recibe mensajes (de noche, o fuera del horario de los archivos), el watermark se frena y esas órdenes no salen. Se puede mitigar con `sql.tables.scan.idle-timeout` en las `properties` del statement.
- **Los mensajes que llegan muy tarde respecto del watermark se descartan sin aviso.** Si un movimiento llega después de que la ventana de su orden ya cerró, no se tiene en cuenta.

### 4.5 `DEEMED` ahora es `PENDING`

El `WHERE` sigue dejando pasar `DEEMED`, pero el `CASE` ya no lo menciona, así que cae en `PENDING`. Eso tiene dos efectos:

- **Los flags** `F0` **y** `F2` **ahora sí se generan**, solo para órdenes `DEEMED`.
- **En el destino,** `orderStatusIdentifier` **sale** `PENDING` para esas órdenes.

Flags resultantes con la versión 2:

| `orderStatusIdentifier` original | `tupiStatus` | Movimiento encontrado | Flag |
|---|---|---|---|
| `DEEMED` | `PENDING` | No | `F0` |
| `DEEMED` | `PENDING` | Sí | `F2` |
| `COMPLETED` | `ACCEPTED` | No | `F3` |
| `REJECTED` | `REJECTED` | Sí | `F4` |
| `COMPLETED` | `ACCEPTED` | Sí | `F1` |
| `REJECTED` | `REJECTED` | No | `F1` |

### 4.6 Cómo se interpreta `termId`

La lógica supone un formato `TRUE|valor` o `FALSE|valor`:

| `termId` de entrada | ¿Pasa el filtro? | `termId` en el destino |
|---|---|---|
| `FALSE\|T123` | Sí | `T123` |
| `TRUE\|T123` | No | (excluida) |
| `NULL` | Sí | `''` |
| `T123` (sin `\|`) | Sí | `''`: **se pierde el valor original** |
| `TUPIREG` | **Sí** (en la versión 1 se excluía) | `''` |

Si todavía llegan valores con el formato anterior, las órdenes `TUPIREG` vuelven a entrar.

### 4.7 Filtro `operationUser LIKE '5V%'`

Solo se consideran los movimientos del core registrados por usuarios que empiezan con `5V`. Un movimiento de la orden registrado por otro usuario no hace match y la orden sale "no encontrado". Hay que confirmar que todos los movimientos relevantes cumplen esa regla.

## 5. Lo que sigue igual

- `movementDate` **y** `movementTime` **de primer nivel** en `azc-apti-payment-order`: en el schema compartido solo existen dentro de `transfer`, pero el error de la versión 1 los lista como columnas propias, así que la tabla real sí los tiene. El schema compartido está desactualizado; conviene pedir el `SHOW CREATE TABLE`.
- **La igualdad de** `movementDate` sigue dejando fuera los cruces de medianoche. Ahora además se combina con `$rowtime`: una orden de las 23:58 cuyo movimiento se publica a las 00:03 no hace match.
- **Columnas que no se usan:** `movementAmount` en los dos lados, `tbr`, `termId` del core y `movementTime`.

## 6. Casos de prueba sugeridos en desa

| # | Caso | Resultado esperado con la versión 2 |
|---|---|---|
| 1 | Orden con un movimiento normal dentro de 10 min | 1 fila `Aceptado`, apenas llega el movimiento |
| 2 | Orden sin movimiento | 1 fila `Rechazado / no encontrado`, unos 10 min después (depende del watermark) |
| 3 | Orden con movimiento normal + extorno | 2 filas `Aceptado`, una con `operationType` terminado en `E` |
| 4 | Movimiento publicado más de 10 min después de la orden | 1 fila `Rechazado / no encontrado`; el movimiento se ignora |
| 5 | Movimiento publicado antes que la orden | 1 fila `Rechazado / no encontrado` |
| 6 | Periodo sin tráfico en el topic del core | Las órdenes sin match no salen hasta que vuelva el tráfico (o hasta el `idle-timeout`) |
| 7 | Orden `DEEMED` | `orderStatusIdentifier = PENDING`, flag `F0` o `F2` |
| 8 | Orden con `termId` sin `\|` (formato anterior) | Pasa el filtro, `termId` vacío en el destino |

## 7. Borrador de correo para el equipo owner

**Asunto:** Revisión de la versión 2 del statement de conciliación

Hola equipo,

Revisamos la nueva versión del statement de conciliación y les compartimos lo que encontramos.

La buena noticia es que con estos cambios el error de despliegue debería quedar resuelto. Al quitar el GROUP BY y usar $rowtime en el join, Flink puede procesarlo como un interval join, que solo genera inserciones, y eso es compatible con el topic destino. Para confirmarlo, recomendamos ejecutar un EXPLAIN del statement y verificar que en el plan aparezca StreamIntervalJoin.

Sin embargo, notamos algunos cambios en el comportamiento que convendría que revisen, porque afectan el resultado de la conciliación:

- Al no haber agrupación, una orden con más de un movimiento en el core (por ejemplo, el normal y su extorno) genera más de una fila en el topic destino.
- El extorno ya no anula la conciliación: una orden con movimiento y extorno sale como "Aceptado" dos veces, y el extorno se identifica por la glosa y no por el campo extorno.
- La ventana de 10 minutos ahora se mide con la hora de llegada de los mensajes a Kafka y no con la hora de la operación. Si los movimientos del core se publican en lotes, algunas órdenes podrían salir como "no encontrado".
- Las órdenes sin movimiento se emiten recién cuando avanza el watermark de ambos topics, por lo que pueden demorarse si el topic del core no recibe mensajes por un tiempo.
- Las órdenes DEEMED ahora salen como PENDING.

Como son definiciones de la lógica del statement, la validación tendría que venir de su lado. Les adjuntamos el detalle con ejemplos y algunos casos de prueba que podrían usar en desa. Si necesitan apoyo con algo de la plataforma, con gusto los ayudamos.

Saludos,
[Tu nombre]
Equipo PEVE
