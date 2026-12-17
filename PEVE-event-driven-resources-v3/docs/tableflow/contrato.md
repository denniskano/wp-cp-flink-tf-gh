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

`mode` es siempre `byos`. `table-formats` es `[ICEBERG]`, `[DELTA]` o los dos. El `provider-integration` tiene que existir en el YAML del cluster con el mismo `cloud`. Son alternativas según la nube, no se mezclan en un cluster.

Azure (ADLS Gen2): `storage-account` y `container`.

```yaml
tableflow_topics:
  - topic-name: azc-peve-transaction
    table-formats: [ICEBERG, DELTA]
    storage:
      mode: byos
      cloud: azure
      storage-account: stpeu2pevedatalaked01
      container: tableflow-peve
      provider-integration: peve-tableflow-byos-des
```

AWS (S3): `bucket`.

```yaml
tableflow_topics:
  - topic-name: azc-peve-transaction
    table-formats: [ICEBERG]
    storage:
      mode: byos
      cloud: aws
      bucket: tableflow-peve-des
      provider-integration: peve-tableflow-byos-aws-des
```

GCP (Cloud Storage): `bucket`. Si el catálogo del cluster es `biglake`, el formato tiene que ser `ICEBERG`.

```yaml
tableflow_topics:
  - topic-name: azc-peve-transaction
    table-formats: [ICEBERG]
    storage:
      mode: byos
      cloud: gcp
      bucket: tableflow-peve-des
      provider-integration: peve-tableflow-byos-gcp-des
```

Lista vacía → baja total vía apply (`tableflow_topics: []`). Deshabilitar borra los archivos de la tabla en el storage externo de forma asíncrona. Ver [limitaciones.md](limitaciones.md).

Storage BYOS: misma región que el cluster; container o bucket vacío la primera vez; no se cambia de location con el topic ya habilitado. El costo de ADLS/S3/GCS es del banco ([costos.md](costos.md)).

## Cluster — providers

```yaml
provider_integrations:
  - display-name: peve-tableflow-byos-des
    cloud: azure              # azure | aws | gcp
```

## Cluster — catalogs

Máx. **1 por `type`** en el cluster. No hay `catalogs:` por topic.  
`display-name` (provider/catalog): charset `[A-Za-z0-9._-]`.  
Un cluster es de una sola nube: los bloques de abajo son alternativas, no se copian juntos. `client_id` y `client_secret` de Unity y Snowflake van en Vault (`…/tableflow/catalogs/{display-name}`), no en el YAML.

Sin sync externo (solo el Iceberg REST Catalog incluido):

```yaml
catalog_integrations: []
```

Unity (Azure, tablas Delta). El catálogo `main` ya existe en Databricks:

```yaml
catalog_integrations:
  - display-name: unity-peve-des
    type: unity
    workspace-endpoint: "https://adb-xxxx.azuredatabricks.net"
    catalog-name: main
```

AWS Glue (Iceberg). El `provider-integration` tiene que existir en el YAML de providers con `cloud: aws`:

```yaml
catalog_integrations:
  - display-name: glue-peve-des
    type: aws_glue
    provider-integration: peve-tableflow-byos-aws-des
```

Lakehouse de Google (Iceberg; antes BigLake). Cluster en GCP, topics con `storage.cloud: gcp`, y el provider integration con `cloud: gcp`. `custom-namespace` es opcional; si se omite, el namespace es el id del cluster:

```yaml
catalog_integrations:
  - display-name: lakehouse-peve-des
    type: biglake
    provider-integration: peve-tableflow-byos-gcp-des
    gcp-project-id: mi-proyecto-gcp
    catalog-name: tableflow_peve
    custom-namespace: peve
```

Snowflake Open Catalog (Iceberg). Para cuentas nuevas, preferir Horizon: federa el Iceberg REST Catalog y no lleva entrada en este YAML.

```yaml
catalog_integrations:
  - display-name: snowflake-oc-peve-des
    type: snowflake_open_catalog
    endpoint: "https://xxxx.snowflakecomputing.com"
    warehouse: my_catalog
    allowed-scope: "session:role:R1"
```

Gravitino no es un `type` de este archivo. Se federa el Iceberg REST Catalog o el lake fuera de este sync.
