# Repos

| Repo | Qué hay |
|---|---|
| PEVE-event-driven-automation (este) | Terraform, scripts |
| PEVE-event-driven-resources-v2 | GitHub Actions |
| PEVE-kafka-connect-resources-v1 | YAML Connect `{CODAPP}/{env}/{use-case}/connects` + `security`; SMT `{CODAPP}/{env}/smt.yaml` |
| PEVE-stream-processing-resources-v2 | YAML Flink `{CODAPP}/{env}/…` |
| PEVE-event-driven-resources-v3 | topics, schemas, RBAC/SA |

Cada job de v2 hace más o menos lo mismo:

1. Checkout de este repo → `./iac` (el pin es `IAC_REF`).
2. Checkout del YAML → `./externo`.
3. Validar que existan los yaml (Connect: `stacks/kafka-connect/scripts/validate-connect-yaml.sh`; SMT: `stacks/connect-plugins/scripts/validate-smt.sh`; Flink: `stacks/flink-*/scripts/validate-yaml.sh`).
4. Flink y eda-core generan el `.tf` en el runner (`gen_*` / `generate_*`). Connect no: lee el YAML directo.
5. Vault y `terraform -chdir=./iac/stacks/<stack>`. eda-core es distinto: arma `./automation` y llama `stacks/eda-core/scripts/terraform_task.sh`.

| Stack | YAML en |
|---|---|
| kafka-connect | PEVE-kafka-connect-resources-v1 (`connects/` + `security/`) |
| connect-plugins | PEVE-kafka-connect-resources-v1 (`{CODAPP}/{env}/smt.yaml`) |
| flink-compute-pool, flink-connections, flink-statements | PEVE-stream-processing-resources-v2 |
| tableflow | PEVE-event-driven-resources-v3 (`clusters/` + `{CODAPP}/…/tableflow/`) |
| eda-core | PEVE-event-driven-resources-v3 |

Los JAR (SMT / UDF) no se versionan aquí. El workflow los baja y pasa la ruta.

Connections AI (guía CODAPP, Vault, CI/CD):  
`PEVE-stream-processing-resources-v2/docs/connections/`.

Ver [DEVELOPER.md](DEVELOPER.md) · [STACKS.md](STACKS.md) · [STATE.md](STATE.md).
