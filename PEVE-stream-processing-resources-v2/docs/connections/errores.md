# Errores frecuentes — connections

| Síntoma | Causa típica |
|---|---|
| `Este job solo esta permitido en la rama …` | Workflow disparado fuera de `automation-v3-flink-stream-processing` |
| YAML “nuevo” no aparece en el plan | PR no mergeado a **`master`**; el job no lee feature branches |
| `falta …/cc-flink-connections.yaml` | Nombre de archivo distinto o carpeta mal ubicada / `CODAPP` incorrecto |
| `type=… no soportado` | Tipo fuera de la lista api_key ([contrato](contrato-yaml.md)) |
| `PROVIDER_KEY_… colisiona` | `connection-name` que al pasar a MAYÚSCULAS/`_` chocan (`my-conn` vs `my_conn`) |
| HCL / Terraform inválido en codegen | `connection-name` con `.`, espacios u otros chars ([contrato](contrato-yaml.md)) |
| `sin valor Vault para PROVIDER_KEY_…` | Secret ausente, mount/`env_hv` mal, o `provider-secret` ≠ nombre en Vault |
| Connection OK pero statement AI falla | Statement antes que connections, o `connection-name` ≠ el del SQL |
| Pool not found | `compute-pool` no desplegado o typo vs display name |
| Apply falla en endpoint / provider | URL mal formada o deployment inexistente; el validador no chequea el formato HTTP |

Operación: [deploy-y-ciclo-de-vida.md](deploy-y-ciclo-de-vida.md). Índice: [README.md](README.md).
