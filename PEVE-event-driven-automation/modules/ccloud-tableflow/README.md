# ccloud-tableflow

El HCL lo genera `stacks/tableflow` (codegen), no un módulo `for_each` aquí.

Recursos:

- `confluent_tableflow_topic` — **solo BYOS** (`azure_data_lake_storage_gen_2` o `byob_aws`)
- `confluent_catalog_integration` — `aws_glue` / `unity` / `snowflake` (Open Catalog)
- data `confluent_provider_integration` — referencia por display-name
- RBAC del SA Tableflow (`CloudClusterAdmin`, `Assigner`, `DeveloperRead` SR)

Apache Gravitino no está en el recurso Terraform de catalog integration de Confluent; federar fuera del sync Tableflow.

Doc: `PEVE-event-driven-resources-v3/docs/tableflow/`.
