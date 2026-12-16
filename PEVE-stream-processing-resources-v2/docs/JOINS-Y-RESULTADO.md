# Joins y tipo de resultado (append, upsert, retract)

Doc de Confluent Cloud Flink (Dedicated). Para equipos que escriben un `INSERT INTO … SELECT` con joins, agregaciones o deduplicación.

La pregunta que responde: **¿lo que produce mi consulta lo acepta mi tópico destino?** Si no, el statement no despliega.

Fuentes oficiales:

- [Dynamic tables y changelog](https://docs.confluent.io/cloud/current/flink/concepts/dynamic-tables.html)
- [Joins](https://docs.confluent.io/cloud/current/flink/reference/queries/joins.html)
- [CREATE TABLE → `changelog.mode`, `value.fields-include`](https://docs.confluent.io/cloud/current/flink/reference/statements/create-table.html)
- [EXPLAIN](https://docs.confluent.io/cloud/current/flink/reference/statements/explain.html)
- [Time and watermarks](https://docs.confluent.io/cloud/current/flink/concepts/timely-stream-processing.html)
- Errores en runtime y DLQ: [ERROR-HANDLING.md](ERROR-HANDLING.md)

## La idea en una frase

Una consulta Flink no produce "filas": produce **cambios**. Hay cuatro:

| Cambio | Significado |
|---|---|
| `+I` | insert: fila nueva |
| `-U` / `+U` | update: retiro la versión anterior / emito la nueva |
| `-D` | delete: retiro una fila que ya había emitido |

Si la consulta **solo emite `+I`**, es *append-only*. Si alguna vez corrige lo que ya emitió (`-U`, `+U`, `-D`), es *updating*. El tópico destino tiene que poder recibir eso.

## El error típico

```
Table sink '…' does not support consuming update and delete changes.
Use a table with a retract changelog mode, or with a PRIMARY KEY and an upsert changelog mode,
or change the query so that it only produces inserts.
Produced by node: GroupAggregate(…)
```

Significa: la consulta es *updating* y el tópico destino es *append*. `Produced by node` dice qué operación genera las correcciones (`GroupAggregate`, `Join`, `Rank`…).

Un tópico **sin key** (solo value) es `append`. Es el caso más común en la plataforma.

Tres salidas, en orden de preferencia:

1. **Cambiar la consulta** para que solo emita `+I` (tablas de abajo). El destino y el consumidor no cambian.
2. **Destino upsert**: PK + `changelog.mode = upsert`. Cambia el tópico y el consumidor (ver [Destino upsert](#destino-upsert)).
3. **Destino retract**: casi nunca sirve fuera de Flink (ver [Destino retract](#destino-retract)).

## Qué emite cada operación

Asumiendo que las tablas origen son `append` (tópicos de eventos sin compactar).

| Operación | Emite | Nota |
|---|---|---|
| `SELECT`, `WHERE`, `CASE`, funciones (`TRY_CAST`, `SPLIT_INDEX`, …) | append | Sin estado |
| `UNION ALL` | append | |
| Ventana `TUMBLE` / `HOP` / `CUMULATE` / `SESSION` + `GROUP BY window_start, window_end, …` | append | Emite una vez, al cerrar la ventana (watermark) |
| `OVER (PARTITION BY … ORDER BY $rowtime …)` | append | |
| `GROUP BY` **sin ventana** | **updating** | Cada evento nuevo corrige el resultado del grupo |
| `SELECT DISTINCT` | **updating** | Es un `GROUP BY` |
| `JOIN` normal (inner) | append | Pero guarda todo el estado (ver joins) |
| `LEFT` / `RIGHT` / `FULL JOIN` normal | **updating** | Emite la fila con `NULL` y la corrige cuando llega el match |
| Interval join (inner o outer) | append | |
| Temporal join (`FOR SYSTEM_TIME AS OF`) | append | |
| Window join | append | |
| `ROW_NUMBER() … ORDER BY $rowtime ASC` + `WHERE rn = 1` (primer evento) | append | Deduplicación |
| `ROW_NUMBER() … ORDER BY $rowtime DESC` + `WHERE rn = 1` (último evento) | **updating** | Cada evento nuevo reemplaza al anterior |
| Top-N (`WHERE rn <= N`) | **updating** | |

Basta **una** operación *updating* en cualquier punto de la consulta para que el resultado sea *updating*. Si una tabla origen es `upsert` (tópico compactado con key), lo que sale de ella también lo es.

## Tipos de join

| Join | Condición | Estado que guarda | Emite | Cuándo usarlo |
|---|---|---|---|---|
| **Normal** | `a JOIN b ON a.k = b.k` | **Todas** las filas de ambos lados, para siempre (salvo `sql.state-ttl`) | inner: append. outer: **updating** | Tablas acotadas o con TTL. Casi nunca entre dos streams de eventos |
| **Interval** | `ON a.k = b.k AND b.$rowtime BETWEEN a.$rowtime - INTERVAL … AND a.$rowtime + INTERVAL …` | Solo las filas dentro del rango; Flink limpia el resto con el watermark | append | **Cruzar dos streams de eventos** que deben ocurrir cerca en el tiempo (orden + confirmación, pedido + pago) |
| **Temporal** | `JOIN r FOR SYSTEM_TIME AS OF a.$rowtime ON a.k = r.k` | La última versión de cada key del lado derecho | append | Enriquecer eventos con una tabla de referencia versionada (tipo de cambio, catálogo de productos) |
| **Window** | Ambos lados con la misma ventana (`TUMBLE`…), join por `window_start`, `window_end` y key | Solo la ventana abierta | append | Cruzar eventos del mismo intervalo fijo (misma hora, mismo día) |

### Interval join: cuándo Flink lo reconoce

Si no se cumplen estas condiciones, Flink **no da error**: lo ejecuta como join normal, con estado infinito y, si es outer, con correcciones.

1. Hay al menos una igualdad de key (`a.k = b.k`).
2. Hay **dos** límites de tiempo: `BETWEEN … AND …`, o `>=` y `<=`. Uno solo no alcanza.
3. Los dos lados de la comparación son **atributos de tiempo**: `$rowtime`, o una columna con `WATERMARK` declarada en el DDL de la tabla origen.

Una columna calculada en la consulta (`TO_TIMESTAMP(CONCAT(fecha, hora))`, `CAST(… AS TIMESTAMP)`) **no** es un atributo de tiempo. Un `BETWEEN` sobre ella es un filtro más dentro de un join normal.

### `LEFT JOIN` interval: cuándo sale la fila sin match

La fila del lado izquierdo sin match se emite **una sola vez**, con `NULL` a la derecha, cuando el watermark pasa el límite superior del rango. No antes. Si el watermark no avanza (ver [Tiempo](#tiempo-rowtime-watermark-y-datos-tardíos)), esa fila no sale nunca.

Con interval join no hay forma de "corregir" esa fila si el match llega tarde: el evento tardío se descarta.

### Temporal join: el lado derecho

Tiene que ser una tabla **versionada**: con `PRIMARY KEY` y watermark. En Confluent, típicamente un tópico compactado con key (tabla `upsert`). Dos tópicos de eventos sin key **no** sirven para temporal join; para eso está el interval join.

## Tiempo: `$rowtime`, watermark y datos tardíos

- **`$rowtime`** es el timestamp del record Kafka (lo pone el productor o el broker). Confluent le define un watermark por defecto. Es el atributo de tiempo disponible sin escribir DDL.
- **Tiempo de negocio** (fecha y hora dentro del evento) solo es atributo de tiempo si el DDL de la tabla origen declara la columna y su `WATERMARK`. Si el productor publica con retraso (batch, archivos, reintentos), `$rowtime` y el tiempo de negocio no coinciden: la ventana mide **llegada a Kafka**, no ocurrencia.
- **Datos tardíos**: ventanas e interval joins **descartan** las filas que llegan con tiempo menor al watermark. No hay error ni DLQ: no aparecen en el resultado.
- **Watermark detenido**: si un tópico o una partición no recibe eventos, el watermark no avanza y nada que dependa de él emite (ventanas, `LEFT JOIN` interval). Se mitiga con `sql.tables.scan.idle-timeout` en `properties` del YAML del statement:

```yaml
properties:
  sql.tables.scan.idle-timeout: "30s"
```

## Estado y `sql.state-ttl`

`GROUP BY` sin ventana, `DISTINCT`, joins normales y deduplicación guardan estado **por key, sin límite**. El statement crece en memoria, CFU y tiempo de checkpoint hasta fallar o encarecerse.

```yaml
properties:
  sql.state-ttl: "1 d"
```

Pasado el TTL, Flink olvida la key. Si después llega un evento de esa key, se trata como nuevo: un join normal **no lo cruza** con lo que ya expiró y un `GROUP BY` empieza de cero. Es pérdida silenciosa: elegir el TTL según el negocio, no "por si acaso".

Interval joins y ventanas limpian su estado con el watermark: no necesitan TTL.

## Destino upsert

Cuando el resultado **tiene** que corregirse (saldo por cuenta, último estado de una orden), el destino debe ser `upsert`:

```sql
CREATE TABLE `destino` (
  orden_id STRING,
  estado   STRING,
  …,
  PRIMARY KEY (orden_id) NOT ENFORCED
)
DISTRIBUTED BY HASH(orden_id) INTO 6 BUCKETS
WITH (
  'changelog.mode'       = 'upsert',
  'kafka.cleanup-policy' = 'compact',
  'value.fields-include' = 'all'
);
```

Lo que cambia para el consumidor:

| Tema | Impacto |
|---|---|
| Key | El record Kafka ahora **tiene key** (la PK), con su key schema en Schema Registry |
| Value | Por defecto (`except-key`) las columnas de la PK van **solo en la key**. Si el consumidor lee solo el value, usar `'value.fields-include' = 'all'` |
| Varias versiones | Llegan varios records por la misma key. Vale el último |
| Deletes | Un `-D` llega como **tombstone** (value `null`). El consumidor no puede fallar con eso |
| Compactación | Kafka termina dejando solo el último record por key |

Cambiar un tópico existente de append a upsert no es solo SQL: afecta el tópico, el schema y al consumidor. Coordinarlo con PEVE antes del PR.

## Destino retract

`'changelog.mode' = 'retract'` escribe cada cambio con un header Kafka `op` (`-U`, `+U`, `-D`; sin header para `+I`). Un consumidor que no lea ese header ve los retiros como filas normales y duplica o suma de más. Útil cuando el que lee es otro statement Flink; casi nunca para un microservicio.

## Verificar con `EXPLAIN` antes del PR

En el SQL workspace de la consola, con el SQL **exacto** del DML:

```sql
EXPLAIN
INSERT INTO `destino`
SELECT …;
```

Usar `INSERT INTO destino`, no solo el `SELECT`: así el plan valida contra el tópico real.

Qué mirar en `== Physical Details ==`:

| Buscar | Qué significa |
|---|---|
| `Changelog mode: retract` / `upsert` en el `StreamSink` | La consulta es *updating*. Contra un destino append, no despliega |
| `StreamJoin` | Join normal (estado sin límite). Si esperabas un interval join, la condición de tiempo no se reconoció |
| `StreamIntervalJoin` | Interval join reconocido |
| `StreamTemporalJoin`, `StreamWindowJoin` | Temporal / window join |
| `StreamGroupAggregate` | `GROUP BY` sin ventana o `DISTINCT`: *updating* |
| `StreamRank` | Deduplicación o Top-N: revisar si es *updating* |
| `State size: medium` / `high` | Estado que crece: revisar TTL o cambiar de join |

## Ejemplo: conciliación de dos streams

Caso real (anonimizado): cruzar órdenes con su confirmación en el core, dentro de un margen de tiempo, y marcar las que no se confirmaron. Destino: tópico Avro sin key.

**Versión que no despliega:**

```sql
INSERT INTO conciliacion
SELECT o.orden_id, …,
       MAX(CASE WHEN c.orden_id IS NOT NULL THEN 1 ELSE 0 END) AS encontrado
FROM ordenes o
LEFT JOIN core c
  ON c.orden_id = o.orden_id
 AND TO_TIMESTAMP(c.fecha_hora) BETWEEN TO_TIMESTAMP(o.fecha_hora) - INTERVAL '10' MINUTE
                                    AND TO_TIMESTAMP(o.fecha_hora) + INTERVAL '10' MINUTE
GROUP BY o.orden_id, …;
```

- El `BETWEEN` usa columnas calculadas: no es interval join, es un `LEFT JOIN` normal (*updating*, estado sin límite).
- El `GROUP BY` sin ventana también es *updating*. Es el nodo que señala el error.

**Versión que despliega:**

```sql
INSERT INTO conciliacion
SELECT o.orden_id, …,
       CASE WHEN c.orden_id IS NULL THEN 'NO_ENCONTRADO' ELSE 'OK' END AS estado
FROM ordenes o
LEFT JOIN core c
  ON c.orden_id = o.orden_id
 AND c.`$rowtime` BETWEEN o.`$rowtime` - INTERVAL '10' MINUTE
                      AND o.`$rowtime` + INTERVAL '10' MINUTE;
```

- Sin `GROUP BY` y con `$rowtime`: interval join, append. `EXPLAIN` muestra `StreamIntervalJoin`.
- Costo de negocio a revisar: si una orden tiene varias filas en el core, salen varias filas; la ventana mide llegada a Kafka; una confirmación que llega después del margen se pierde y la orden queda `NO_ENCONTRADO`.

## Checklist antes del PR

- [ ] Sé si mi consulta es append o *updating* (tabla de operaciones).
- [ ] Sé si mi destino es append (sin key) o upsert (con PK).
- [ ] Si cruzo dos streams de eventos, uso interval join sobre `$rowtime` (o columnas con `WATERMARK`), no sobre columnas calculadas.
- [ ] Si uso `GROUP BY`, `DISTINCT` o join normal: el destino es upsert, o hay `sql.state-ttl` y entiendo qué se pierde.
- [ ] Entiendo qué pasa con eventos tardíos y con tópicos sin tráfico (`idle-timeout`).
- [ ] Si el destino es upsert: el consumidor maneja key, varias versiones por key y tombstones.
- [ ] Corrí `EXPLAIN INSERT INTO …` y el `StreamSink` es compatible con el destino.
