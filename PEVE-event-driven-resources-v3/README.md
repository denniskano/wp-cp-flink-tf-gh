# PEVE-event-driven-resources-v3

YAML del **core EDA**: topics, Schema Registry, RBAC, y **Tableflow** (BYOS).

No hay Terraform ni workflows aquí.

## Repos

| Repo | Rol |
|---|---|
| **PEVE-event-driven-automation** | Terraform (`eda-core`, `tableflow`, …) |
| **PEVE-event-driven-resources-v2** | Workflows (`peve-resources-*`, `deploy-tableflow-*`, …) |
| **PEVE-event-driven-resources-v3** (este) | YAML core + Tableflow |
| **PEVE-kafka-connect-resources-v1** | YAML Connect |
| **PEVE-stream-processing-resources-v2** | YAML Flink. IA y Streaming Agents: `docs/flink-ia.md`, `docs/streaming-agents/` |

## Layout

```
clusters/{cluster}/                 # NO es un CODAPP (ej. azure_eu2_kafka01)
  desa|cert|prod/
    tableflow/
      cc-provider-integration.yaml
      cc-catalog.yaml
    security/
      cc-tableflow-rbac-{des|cer|pro}.yaml

{CODAPP}/                           # PEVE, APPV, … (apps)
  desa|cert|prod/
    topics/cc-*-topics.yaml
    security/cc-*-rbac-{des|cer|pro}.yaml
    governance/sr-*-subjects.yaml
    asyncapi/
    tableflow/
      cc-tableflow.yaml             # enables de topics de ESTA app
```

Tableflow: [docs/tableflow/](docs/tableflow/).  
Orden: eda-core (topic) → tableflow **cluster** → tableflow **topics**.

`{CODAPP}/desa/{use-case}/topics/{nombre}.yaml` **no** lo leen los `generate_*` de eda-core.
