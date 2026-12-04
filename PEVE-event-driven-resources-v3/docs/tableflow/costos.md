# Costos Tableflow (BYOS)

Modelo PEVE: **solo BYOS**. El lake (ADLS Gen2, S3 o GCS, según la nube del cluster) es del banco. Confluent Managed Storage no se usa: no entran en la factura los meters de storage, requests ni transfer de CMS.

Supuesto de esta nota y de [Tableflow-cost-calculator.xlsx](Tableflow-cost-calculator.xlsx): el cluster de origen es **Dedicated** y los topics **ya existen**. La calculadora cubre **solo los cargos de Tableflow**: no incluye costos de los topics ni de Kafka, ni el storage del destino.

Fuentes de producto: [Tableflow Billing](https://docs.confluent.io/cloud/current/topics/tableflow/concepts/tableflow-billing.html), [billing general](https://docs.confluent.io/cloud/current/billing/overview.html). Las tarifas unitarias de Tableflow **no están publicadas** en esa doc. Las del Excel y del HTML son las de la **tabla 9 del contrato** (vigente del 2026-07-24 al 2029-07-23): 0.10 USD por topic-hora y 0.04 USD por GB procesado, iguales en AWS, Azure y GCP, en cualquier región. Van en gris: no son un input de la estimación. El índice upsert se cobra a la misma tarifa de GB y el contrato no tiene tramos.

## Qué cobra Confluent

No hay fee de activación. El cobro empieza al habilitar el topic y se corta al deshabilitarlo. Lo ya consumido sale en la factura del mes. Billing horario, UTC; un uso menor a una hora se cobra la hora completa.

| Meter | Qué es | BYOS |
|---|---|---|
| Topic-hour | Una hora por cada topic con Tableflow enabled. Cubre dataflow, monitoreo y conexiones a query engines y catálogos. | Sí |
| GB processed | GB que Tableflow **lee**: materialización inicial del log, compaction, y (solo upsert) el índice, que se repite y escala con el tamaño del índice. | Sí |
| CMS storage / GET / PUT / transfer | Storage administrado por Confluent. | **No.** $0 en Confluent. |

- Dual `ICEBERG` + `DELTA` en el mismo topic se cobra **una vez** (un topic-hour, un GB processed), no por formato.
- El sync a Glue / Unity / Snowflake Open Catalog no es un meter aparte: va dentro del topic-hour. El Iceberg REST Catalog incluido tampoco se factura aparte.
- GB = GiB (2^30). En este contrato el precio no cambia por nube, región ni cantidad de topics. La hoja `Tarifas` muestra esos dos precios y está protegida (sin contraseña).

### Mes 1 vs régimen estable

`GB processed` del primer mes incluye el **backfill**: Tableflow lee el topic desde el inicio del log (retención que todavía exista). El Excel lo separa por topic: `GB que el topic tiene hoy` se cobra solo en el primer mes y `GB nuevos por mes` (más compaction) en todos los meses.

### Kafka storage

Al habilitar Tableflow, Confluent indica que **deja de cobrar la replicación de storage de Kafka** de ese topic, con un ahorro efectivo de hasta ~67%. El storage base del topic sigue existiendo.

El modelo no incluye costos ni ahorros de almacenamiento Kafka. Contrastar cualquier ahorro por separado con la factura del cluster.

## Qué cobra el banco (fuera de Confluent)

| Ítem | Dónde aparece |
|---|---|
| Capacidad del storage de destino (ADLS, S3 o GCS) | Factura del cloud |
| Transacciones del storage (PUT/GET de Parquet, metadata Iceberg/Delta) | Factura del cloud |
| Egress si el engine (Databricks, Snowflake, Spark) lee cross-region o sale de la red | Factura del cloud / del engine |
| Private Link / peering hacia el lake, CMK, lifecycle | Factura del cloud |
| Compute del engine que consulta la tabla | Factura del engine, no de Tableflow |
| Plan de soporte Confluent (mínimo o % del uso) e impuestos | Factura Confluent |

Todo lo de esta sección queda **fuera de la calculadora**. Los GiB procesados por Tableflow miden lecturas de procesamiento, no capacidad almacenada.

Provider integration e IAM son costo operativo (una vez por storage), no un meter `TABLEFLOW_*`.

## Cómo usar la calculadora

Pensada para los equipos de negociación: llenan las celdas amarillas y ven el resultado en la misma hoja. El Excel y el [HTML](tableflow-calculator.html) tienen el mismo diseño y dan los mismos números.

1. Hoja `Estimación` (sin protección), arriba a la izquierda, **Datos generales**: destino de las tablas (`Azure - ADLS Gen2`, `AWS - S3` o `Google Cloud - GCS`) y meses a estimar. El precio por topic-hora, el precio por GB y el cluster (Dedicated) aparecen en gris como referencia.
2. Debajo, **Topics**: un topic por fila (hasta 100) con `GB que el topic tiene hoy` (se lee una sola vez, en el primer mes), `GB nuevos por mes` y `¿Actualiza registros?` (SI/NO). Si es SI, también `GB de índice por mes`. Cada fila muestra su costo del primer mes, de cada mes siguiente y del periodo, y una columna `Aviso` si falta un dato.
3. Arriba a la derecha, **Resultado**: topics incluidos, primer mes, cada mes siguiente, total del periodo y un estado (`OK`, o qué falta corregir).
4. Hoja `Tarifas` (protegida, sin contraseña): los dos precios del contrato por destino y los supuestos fijos: 730 horas por mes (24x7) y un factor de compaction de 1.0 (por cada GB nuevo se lee 1 GB extra, hasta medirlo en un piloto). No se tocan para estimar. Si cambia el contrato, regenerar el libro con `calculadora/generar.py`. Un periodo que pase del 2029-07-23 no tiene tarifa garantizada.

Ejemplo con los datos de muestra (cuatro topics en Azure, uno que actualiza registros): primer mes = $571.20, cada mes siguiente = $545.60 y total de 12 meses = $6,572.80.

No se modela el ahorro de replicación de Kafka: el pricing publica $0.08/GB-mes como precio pre-replicación y no hay base para restarlo.

**Reproducción:** con Python 3 y `openpyxl`, ejecutar `python3 calculadora/generar.py` desde este directorio. Para validar, con `formulas` instalado, ejecutar `python3 calculadora/validar.py`: recalcula copias temporales con siete casos (incluidos los avisos de datos faltantes) y las compara contra un modelo de referencia escrito aparte. No toca el archivo publicado.
