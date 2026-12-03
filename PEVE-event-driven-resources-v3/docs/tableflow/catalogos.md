# Catálogos

| Type YAML | Destino | Notas |
|---|---|---|
| `aws_glue` | AWS Glue Data Catalog | Solo con `provider-integration` **cloud: aws** (cluster AWS). No usar con PI Azure. |
| `unity` | Databricks Unity (Delta) | Preferido en Azure; client_id/secret en Vault |
| `snowflake_open_catalog` | Snowflake Open Catalog / Polaris managed | Preferir Horizon (federación REST) en cuentas nuevas |
| `gravitino` | Apache Gravitino | **No** en `confluent_catalog_integration`; federar al REST Catalog de Tableflow o al lake fuera de este sync |

También existe el **Iceberg REST Catalog** incluido en Tableflow (sin YAML de sync). `catalog_integrations: []` es válido.

Integraciones = cluster. Al activar un topic, se publica a los catálogos del cluster compatibles con el formato (ICEBERG/DELTA). Solo topics BYOS se sincronizan a un catálogo externo; Confluent Managed Storage no publica ahí (y este diseño no lo usa).

`display-name` de catálogo/provider: solo `[A-Za-z0-9._-]` (path Vault / resource TF).
