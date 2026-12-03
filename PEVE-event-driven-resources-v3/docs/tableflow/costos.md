# Costos Tableflow (BYOS)

Modelo PEVE: **solo BYOS**. El lake (ADLS Gen2, o S3 si el cluster es AWS) es del banco. Confluent Managed Storage no se usa: no entran en la factura los meters de storage, requests ni transfer de CMS.

Supuesto de esta nota y de [Tableflow-cost-calculator.xlsx](Tableflow-cost-calculator.xlsx): el topic Kafka **ya existe**. No se incluye crear el topic, particiones ni el Schema Registry base.

Fuentes de producto: [Tableflow Billing](https://docs.confluent.io/cloud/current/topics/tableflow/concepts/tableflow-billing.html), [billing general](https://docs.confluent.io/cloud/current/billing/overview.html). Las tarifas del perfil de ejemplo son ilustrativas. Para estimar un clúster real, usa los precios de su cotización o contrato.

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

`GB processed` del primer mes incluye el **backfill**: Tableflow lee el topic desde el inicio del log (retención que todavía exista). En el Excel, separar esa lectura inicial de los GiB procesados del mes para no contarla dos veces.

### Kafka storage

Al habilitar Tableflow, Confluent indica que **deja de cobrar la replicación de storage de Kafka** de ese topic, con un ahorro efectivo de hasta ~67%. El storage base del topic sigue existiendo.

El modelo no incluye costos ni ahorros de almacenamiento Kafka. Contrastar cualquier ahorro por separado con la factura del cluster.

## Qué cobra el banco (fuera de Confluent)

| Ítem | Dónde aparece |
|---|---|
| Capacidad ADLS (hot/cool/archive) del container BYOS | Factura Azure |
| Transacciones del storage (PUT/GET de Parquet, metadata Iceberg/Delta) | Factura Azure |
| Egress si el engine (Databricks, Snowflake, Spark) lee cross-region o sale de la red | Factura Azure / del engine |
| Private Link / peering hacia el lake, CMK, lifecycle | Factura Azure |
| Compute del engine que consulta la tabla | Factura del engine, no de Tableflow |
| Plan de soporte Confluent (mínimo o % del uso) e impuestos | Factura Confluent, no está en el Excel |

Los ítems de esta sección quedan fuera de la calculadora. Los GiB procesados por Tableflow miden lecturas de procesamiento, no capacidad almacenada.

Provider integration e IAM son costo operativo (una vez por storage), no un meter `TABLEFLOW_*`.

## Cómo usar la calculadora

1. En `Estimación`, selecciona el perfil de clúster/región, el modo y el formato. El perfil **Ejemplo** permite probar el libro sin cotización. Para presupuestar, usa uno de los perfiles de contrato y completa los precios unitarios en `Tarifas`; no se descargan precios en vivo.
2. Edita solo las celdas amarillas. Para cada período indica topics, horas facturables por topic y GiB procesados agregados entre todos los topics. Si no tienen el mismo horario, calcula los grupos por separado.
3. Ingresa el backfill adicional solo en el primer mes y los GiB de índice solo en upsert. El formato dual no multiplica ningún cargo. Un perfil sin los precios necesarios no muestra un total.

Ejemplo ilustrativo en USD: 1 topic × 730 h × 0.10 = 73.00. Primer mes: (100 + 40 de backfill) × 0.04 = 5.60 adicionales, **78.60** en total. Mes estable: 50 × 0.04 = 2.00 adicionales, **75.00** en total.

**Reproducción:** con Python 3 y `XlsxWriter`, ejecutar `python3 calculadora/generar.py` desde este directorio. Para validar el archivo distribuido con `openpyxl` y LibreOffice Calc, ejecutar `python3 calculadora/validar.py`. Las pruebas recalculan copias temporales, no el archivo de trabajo.
