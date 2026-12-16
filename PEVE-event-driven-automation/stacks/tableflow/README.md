# tableflow

Habilita Tableflow (Iceberg/Delta) sobre topics existentes (**solo BYOS**).

Doc apps / plataforma: `PEVE-event-driven-resources-v3/docs/tableflow/` (`costos.md`, `limitaciones.md`: BYOS, región, esquema, baja del lake).

## Dos scopes

| Scope | YAML | State key (aprox.) |
|---|---|---|
| **cluster** | `clusters/{cluster}/{env}/tableflow/` + `security/cc-tableflow-rbac-*.yaml` | `{env}/clusters/{cluster}/tableflow/tf-tableflow-cluster.tfstate` |
| **topics** (CODAPP) | `{CODAPP}/{env}/tableflow/cc-tableflow.yaml` | `{env}/{CODAPP}/{cluster}/ccloud-tableflow/tf-tableflow.tfstate` |

## Codegen

- `gen_tableflow_cluster_dinamic.sh` → catalog + data provider + RBAC SA  
- `gen_tableflow_topics_dinamic.sh` → `confluent_tableflow_topic` (Azure ADLS Gen2 o AWS S3)
- `collect-catalog-vault-paths.sh` / `build-catalog-secrets.sh` → unity/snowflake → `TF_VAR_catalog_secrets`

Provider integrations: **data source** por `display-name` — Azure/GCP → `confluent_provider_integration_setup`; AWS v1 → `confluent_provider_integration`.  
Catálogos: `depends_on` RBAC (evita 403 en primer apply).  
Tableflow API key: variables del provider (Vault).  
SA Tableflow: workflows lo leen de `security/cc-tableflow-rbac-*.yaml` (no hardcode efectivo en apply).  
Catalog secrets (unity/snowflake): archivo temporal en CI, no `GITHUB_ENV`.  
`managed_storage`: **no soportado**.  
Baja: editar YAML (`tableflow_topics: []` o quitar catalog) + plan-apply (sin workflow destroy).

## Catálogos

`aws_glue` · `unity` · `snowflake_open_catalog` · `biglake` (Lakehouse runtime catalog de Google, Iceberg, PI `cloud: gcp`) — máx. 1 por type/cluster.  
Topics: `storage.cloud` `azure` | `aws` | `gcp` (`bucket` en AWS y GCS). Provider `confluent` `>= 2.87` por `biglake_metastore` y `google_cloud_storage`.  
`gravitino`: no en Terraform Tableflow sync; federación aparte.
