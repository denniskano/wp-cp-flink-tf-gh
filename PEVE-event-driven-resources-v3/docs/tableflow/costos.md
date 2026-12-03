# Costos Tableflow (BYOS)

Modelo PEVE: **solo BYOS**. El lake (ADLS Gen2, o S3 si el cluster es AWS) es del banco. Confluent Managed Storage no se usa: no entran en la factura los meters de storage, requests ni transfer de CMS.

Supuesto de esta nota y de [Tableflow-cost-calculator.xlsx](Tableflow-cost-calculator.xlsx): el topic Kafka **ya existe**. No se incluye crear el topic, particiones ni el Schema Registry base.

Fuentes de producto (dic-2026): [Tableflow Billing](https://docs.confluent.io/cloud/current/topics/tableflow/concepts/tableflow-billing.html), [billing general](https://docs.confluent.io/cloud/current/billing/overview.html). Las tarifas unitarias **no están publicadas** en esa doc; la página de pricing describe el modelo (topics $/h + GB procesados) sin números de Tableflow. Las celdas amarillas del Excel son estimaciones editables. Validar contra el quote o el contrato BCP antes de usar una cifra.

## Qué cobra Confluent

No hay fee de activación. El cobro empieza al habilitar el topic y se corta al deshabilitarlo. Lo ya consumido sale en la factura del mes. Billing horario, UTC; un uso menor a una hora se cobra la hora completa.

| Meter | Qué es | BYOS |
|---|---|---|
| Topic-hour | Una hora por cada topic con Tableflow enabled. Cubre dataflow, monitoreo y conexiones a query engines y catálogos. | Sí |
| GB processed | GB que Tableflow **lee**: materialización inicial del log, compaction, y (solo upsert) el índice, que se repite y escala con el tamaño del índice. | Sí |
| CMS storage / GET / PUT / transfer | Storage administrado por Confluent. | **No.** $0 en Confluent. |

- Dual `ICEBERG` + `DELTA` en el mismo topic se cobra **una vez** (un topic-hour, un GB processed), no por formato.
- El sync a Glue / Unity / Snowflake Open Catalog no es un meter aparte: va dentro del topic-hour. El Iceberg REST Catalog incluido tampoco se factura aparte.
- GB = GiB (2^30). Precios de lista en USD y varían por cloud, región y commitment (incluido Advantage Packages por cantidad de topics). El Excel no modela commitment ni descuento de contrato.

### Mes 1 vs régimen estable

`GB processed` del primer mes incluye el **backfill**: Tableflow lee el topic desde el inicio del log (retención que todavía exista). Después el variable es sobre todo compaction y, si el write mode es upsert, el índice. Un solo número mensual en el Excel mezcla ambos. Para un estimado serio, separar GB de backfill y GB mensuales de mantenimiento.

### Kafka storage

Al habilitar Tableflow, Confluent indica que **deja de cobrar la replicación de storage de Kafka** de ese topic, con un ahorro efectivo de hasta ~67%. El storage base del topic sigue existiendo.

La página de pricing de Kafka publica ~$0.08/GB-mes como precio **pre-replicación**. El Excel multiplica ese valor por el factor de réplica (default 3) y lo resta del total. Eso puede **sobreestimar el ahorro** si $0.08 ya no incluye la réplica. Tratar `05_RESULTADO` filas de ahorro y el total neto como ilustración, no como factura, hasta contrastar con un invoice del cluster.

## Qué cobra el banco (fuera de Confluent)

| Ítem | Dónde aparece |
|---|---|
| Capacidad ADLS (hot/cool/archive) del container BYOS | Factura Azure |
| Transacciones del storage (PUT/GET de Parquet, metadata Iceberg/Delta) | Factura Azure |
| Egress si el engine (Databricks, Snowflake, Spark) lee cross-region o sale de la red | Factura Azure / del engine |
| Private Link / peering hacia el lake, CMK, lifecycle | Factura Azure |
| Compute del engine que consulta la tabla | Factura del engine, no de Tableflow |
| Plan de soporte Confluent (mínimo o % del uso) e impuestos | Factura Confluent, no está en el Excel |

El footprint en el lake no es 1:1 con el GB retenido en Kafka: Parquet comprime, y la compaction reescribe archivos. La hoja `04_BYOS_Azure` usa GB, $/GB-mes y ops/GB que hay que editar. No incluye egress ni private endpoints.

Provider integration e IAM son costo operativo (una vez por storage), no un meter `TABLEFLOW_*`.

## Cómo usar la calculadora

1. `02_INPUTS`: topics, horas/mes (730 ≈ 24×7), GB processed, modo `BYOS`, GB y tarifas ADLS.
2. `03_RATES`: reemplazar topic-hour y $/GB con el quote. Los tramos 11–1000 topics del Excel son una reconstrucción; la doc solo describe el cobro por topic-hora, no publica la tabla de tiers ni si el descuento es marginal o sobre el volumen entero.
3. `05_RESULTADO`: Confluent (topic-hours + GB) + ADLS. Ignorar CMS si el modo es BYOS.
4. `06_ESCENARIOS`: números **fijos** (730 h, $0.04/GB, lake ≈ 0.8 × GB processed). No se recalculan si cambias `03_RATES`. El número vivo está en `05_RESULTADO`.
5. `07_CHECKLIST`: qué entra en cada factura.

Ejemplo con defaults del archivo (1 topic, 730 h, tarifa ilustrativa $0.10/topic-hora, 100 GB × $0.04): ~$73 + ~$4 ≈ **$77/mes Confluent**, más ADLS. Esa tarifa no está confirmada.

### Límites conocidos del Excel

Peer review (dic-2026), sin corregir en el archivo:

- Tarifas y tramos no verificados contra pricing público ni quote.
- Ahorro de replicación Kafka puede estar inflado (ver arriba). `B38` lo resta del total.
- No separa backfill del mes 1 ni el índice upsert (hay un input, default 0).
- `ICEBERG+DELTA` y las tarifas de requests CMS no cambian ninguna fórmula. Un typo en `Storage mode` distinto de `CMS` deja CMS en $0 sin avisar.
- BYOS de escenarios confunde flujo mensual (GB processed) con acumulado en el lake.
- No incluye soporte Confluent ni impuestos. Horas parciales se redondean a 730.
- El archivo no trae valores cacheados: Excel recalcula al abrir; un visor que no evalúe fórmulas muestra celdas vacías.
