# Catálogos

| Type YAML | Destino | Notas |
|---|---|---|
| `aws_glue` | AWS Glue Data Catalog | Iceberg. Solo con `provider-integration` **cloud: aws** (cluster AWS). |
| `unity` | Databricks Unity (Delta) | Preferido en Azure; client_id/secret en Vault |
| `biglake` | Google Cloud Lakehouse runtime catalog (antes BigLake metastore) | Iceberg. Solo con `provider-integration` **cloud: gcp** y el topic en un bucket GCS. BigQuery consulta desde ahí. No usa client_id/secret: la identidad es el provider integration. |
| `snowflake_open_catalog` | Snowflake Open Catalog / Polaris managed | Preferir Horizon (federación REST) en cuentas nuevas |
| `gravitino` | Apache Gravitino | **No** en `confluent_catalog_integration`; federar al REST Catalog de Tableflow o al lake fuera de este sync |

También existe el **Iceberg REST Catalog** incluido en Tableflow (sin YAML de sync). `catalog_integrations: []` es válido.

Integraciones = cluster. Al activar un topic, se publica a los catálogos del cluster compatibles con el formato (ICEBERG/DELTA). Solo topics BYOS se sincronizan a un catálogo externo; Confluent Managed Storage no publica ahí (y este diseño no lo usa).

`display-name` de catálogo/provider: solo `[A-Za-z0-9._-]` (path Vault / resource TF).

## Google: Lakehouse runtime catalog

En un cluster de Confluent en Google Cloud, `type: biglake` publica las tablas **Iceberg** al Lakehouse runtime catalog. BigQuery lee esa metadata y los archivos del bucket. El catálogo ya existe en el proyecto GCP; Tableflow crea el namespace (por defecto el id del cluster, o `custom-namespace`) y una tabla por topic.

```yaml
provider_integrations:
  - display-name: peve-tableflow-byos-gcp-des
    cloud: gcp

catalog_integrations:
  - display-name: lakehouse-peve-des
    type: biglake
    provider-integration: peve-tableflow-byos-gcp-des
    gcp-project-id: mi-proyecto-gcp
    catalog-name: tableflow_peve
    custom-namespace: peve          # opcional
```

El topic correspondiente lleva `storage.cloud: gcp` y `bucket`. Hace falta provider `confluent` `>= 2.87`. Los clusters Azure de PEVE no usan este tipo: ahí el catálogo es `unity`.

## Ejemplo: qué llega a Unity Catalog

Unity Catalog solo recibe tablas **Delta**. El enable de desa (`PEVE/desa/tableflow/cc-tableflow.yaml`) está en `ICEBERG` y `catalog_integrations` está vacío, así que hoy no se publica nada. Este ejemplo es lo que se crea cuando el topic incluye `DELTA` y el cluster tiene la integración `unity` activa (`catalog-name: main` en el YAML comentado).

El dato no se copia a Databricks. Tableflow escribe los archivos Delta en el storage del banco y a Unity Catalog le manda la **metadata**: nombre, columnas y la ruta de esos archivos. Databricks lee el lake.

### Topic que se materializa

`azc-peve-transaction` (PEVE, desa, 6 particiones, `cleanup.policy: delete`). Lo alimenta el conector datagen `peve-datagen-source-connector-01` con el quickstart `TRANSACTIONS` (Avro). Esos son todos los campos del value:

| Campo | Tipo Avro | Columna en la tabla |
|---|---|---|
| `transaction_id` | `long` | `transaction_id` `BIGINT` |
| `card_id` | `long` | `card_id` `BIGINT` |
| `user_id` | `string` | `user_id` `STRING` |
| `purchase_id` | `long` | `purchase_id` `BIGINT` |
| `store_id` | `int` | `store_id` `INT` |

El conector no define `schema.keyfield`, así que la key del record va nula y en la tabla queda la columna `key`. Tableflow suma, en toda tabla, la metadata del record Kafka: `$$topic`, `$$partition`, `$$offset`, `$$timestamp`, `$$timestamp-type`, `$$leader-epoch`, `$$headers` (mapa de string a bytes), `$$raw-key` y `$$raw-value`.

### Qué crea Tableflow en Unity

El catálogo ya existe en Databricks: es el `catalog-name` del YAML (`main`). Tableflow no lo crea.

| Objeto en Unity | Nombre en este ejemplo | Quién lo crea |
|---|---|---|
| Catálogo | `main` | Databricks, antes de la integración |
| Schema | el id del cluster Kafka, `lkc-xxxxxxxx` | Tableflow, al activar la integración |
| Tabla externa Delta | `azc-peve-transaction` | Tableflow, al habilitar el topic en `DELTA` |

La tabla apunta al container del YAML. La ruta real sale en la consola (topic → Tableflow → Table Location); la forma es:

```text
abfss://tableflow-peve@stpeu2pevedatalaked01.dfs.core.windows.net/tableflow/env-xxxxx/lkc-xxxxxxxx/v1/…/
```

Cada snapshot nuevo y cada cambio de esquema compatible se publican de nuevo en esa tabla. Un evento suele poder consultarse unos 5 minutos después de producirse.

### Consulta

En Databricks SQL, con backticks porque el id del cluster y el topic llevan guion. El schema se confirma con `SHOW SCHEMAS IN main`.

```sql
SELECT
  `key`,
  transaction_id,
  card_id,
  user_id,
  purchase_id,
  store_id,
  `$$topic`,
  `$$partition`,
  `$$offset`,
  `$$timestamp`,
  `$$timestamp-type`,
  `$$leader-epoch`,
  `$$headers`,
  `$$raw-key`,
  `$$raw-value`
FROM main.`lkc-xxxxxxxx`.`azc-peve-transaction`
LIMIT 100;
```

La tabla es de solo lectura. Para que este topic entre en ese `SELECT` hace falta `table-formats: [DELTA]` o `[ICEBERG, DELTA]` en su enable, y la integración `unity` desplegada en el cluster. `ICEBERG` solo no se publica en Unity.
