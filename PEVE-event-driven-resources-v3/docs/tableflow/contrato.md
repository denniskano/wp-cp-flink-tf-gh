# Contrato YAML — Tableflow

## Layout

```text
clusters/{cluster}/{env}/
  tableflow/
    cc-provider-integration.yaml
    cc-catalog.yaml
  security/
    cc-tableflow-rbac-{des|cer|pro}.yaml

{CODAPP}/{env}/
  tableflow/
    cc-tableflow.yaml
```

Ejemplo cluster: `clusters/azure_eu2_kafka01/desa/tableflow/`.  
Ejemplo app: `PEVE/desa/tableflow/cc-tableflow.yaml`.

## Topics (CODAPP)

```yaml
tableflow_topics:
  - topic-name: azc-peve-transaction
    table-formats: [ICEBERG]   # y/o DELTA
    storage:
      mode: byos                # único permitido
      cloud: azure              # azure | aws
      storage-account: …
      container: …
      provider-integration: peve-tableflow-byos-des
```

AWS: `bucket` en lugar de storage-account/container.

Lista vacía → baja total vía apply (`tableflow_topics: []`). Deshabilitar borra los archivos de la tabla en el storage externo de forma asíncrona. Ver [limitaciones.md](limitaciones.md).

Storage BYOS: misma región que el cluster; container o bucket vacío la primera vez; no se cambia de location con el topic ya habilitado. El costo de ADLS/S3 es del banco ([costos.md](costos.md)).

## Cluster — providers

```yaml
provider_integrations:
  - display-name: peve-tableflow-byos-des
    cloud: azure
```

## Cluster — catalogs

```yaml
catalog_integrations: []       # OK (solo Iceberg REST incluido)
# Azure típico:
# - display-name: unity-peve-des
#   type: unity
#   workspace-endpoint: "https://…"
#   catalog-name: main
# aws_glue: solo si el PI referenciado tiene cloud: aws
```

Máx. **1 por `type`** en el cluster. No hay `catalogs:` por topic.  
`display-name` (provider/catalog): charset `[A-Za-z0-9._-]`.
