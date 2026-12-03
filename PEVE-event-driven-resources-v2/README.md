# PEVE-event-driven-resources-v2

GitHub Actions (workflows) para desplegar stacks de Confluent / Flink / Connect / Temporal.  
El YAML de cada app **no** vive aquí: está en los repos de resources (`PEVE-stream-processing-resources-v2`, `PEVE-kafka-connect-resources-v1`, `PEVE-event-driven-resources-v3`, …). El IAC está en `PEVE-event-driven-automation`.

## Flink (stream processing)

| Workflow | Stack IAC | YAML |
|---|---|---|
| `deploy-compute-pools-{desa,cert,prod}-2-0` | `flink-compute-pool` | stream-processing-resources-v2 `{CODAPP}/{env}/compute-pool/` |
| `deploy-flink-connections-{desa,cert,prod}-2-0` | `flink-connections` | `{CODAPP}/{env}/connections/` |
| `deploy-flink-statements-{desa,cert,prod}-2-0` | `flink-statements` | `{CODAPP}/{env}/{pipeline}/` |

Doc connections: `PEVE-stream-processing-resources-v2/docs/connections/`.

## Tableflow (BYOS)

| Workflow | Scope | YAML (resources-v3) |
|---|---|---|
| `deploy-tableflow-cluster-{desa,cert,prod}-2-0` | cluster | `clusters/{cluster}/{env}/tableflow/` + RBAC SA |
| `deploy-tableflow-topics-{desa,cert,prod}-2-0` | CODAPP | `{CODAPP}/{env}/tableflow/cc-tableflow.yaml` |

Doc: `PEVE-event-driven-resources-v3/docs/tableflow/`.

## Notas operativas

- Rama **`automation-v3-flink-stream-processing`**.
- YAML desde **`master`** del repo de resources.
- `iac_ref` → branch/tag del IAC si aún no está en `master`.

Connect, plugins, Temporal, eda-core: ver `.github/workflows/`.
