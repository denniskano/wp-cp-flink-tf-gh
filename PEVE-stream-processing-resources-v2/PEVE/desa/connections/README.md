# Connections Flink (PEVE / desa)

Guía por tema: [docs/connections/](../../../docs/connections/)  
Checklist primera vez: [checklist-codapp.md](../../../docs/connections/checklist-codapp.md)

## Este ambiente

| Ítem | Valor |
|---|---|
| Archivo | `cc-flink-connections.yaml` (nombre fijo) |
| Workflow | `Deploy Flink Connections-Desa-2.0` |
| Rama workflow | `automation-v3-flink-stream-processing` |
| YAML que aplica | `master` de este repo (merge antes del run) |
| Action | solo `plan-apply` (CI plan → CD apply) |
| Vault | `peve/kv2/data/dev/peve/ccloud/flink-connections/{provider-secret}` → field `secret` |

Reemplaza `REPLACE` en el `endpoint` por el deployment real de Azure OpenAI.
