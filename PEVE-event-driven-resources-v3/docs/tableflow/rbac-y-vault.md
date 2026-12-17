# Vault y RBAC — Tableflow

## Vault

```text
{mount}/kv2/data/{env_hv}/peve/ccloud/{SA_TABLEFLOW}/{AK_TABLEFLOW}
  username → TABLEFLOW_API_KEY
  password → TABLEFLOW_API_SECRET

# Cloud API key Terraform (crear role bindings / data sources)
…/{SA_PATH}/{AK_TERRAFORM} → CONFLUENT_CLOUD_API_KEY / SECRET

# unity / snowflake_open_catalog (por display-name del catalog)
…/tableflow/catalogs/{display-name}
  client_id / client_secret
```

**Confirmar en ops:** `AK_*_CRMAN_COMPPOOL_01` bajo el path del SA Tableflow.  
Si la cloud key es del SA Tableflow, ese SA ya necesita privilegio alto para auto-asignarse RBAC (auto-referencial). Preferible: cloud key de un SA admin distinto (path Vault ≠ grantee) y Tableflow API key del SA Tableflow.

`desa` → `env_hv=dev`, mount `peve`.  
`cert`/`prod` → mount `cos`.  
aws_glue y biglake no necesitan secrets de catálogo: usan el provider integration.  
Vault ≠ KMS del lake: el cifrado del storage es del cloud.

Los workflows leen el **SA desde** `clusters/.../security/cc-tableflow-rbac-*.yaml` (`service-account` = `^SA_[A-Z0-9_]+$`) → Vault + `TF_VAR_tableflow_sa_display_name`.  
Secrets de catálogo (unity/snowflake): archivo temporal `umask 077` solo en el step plan/apply (no `GITHUB_ENV`).

## RBAC (SA Tableflow, 1 por env)

| Rol | Scope |
|---|---|
| CloudClusterAdmin | Kafka cluster |
| Assigner | provider integrations BYOS |
| DeveloperRead | Schema Registry `subject=*` |

`cc-tableflow-rbac-*.yaml`: exactamente **1** archivo; `roles:` debe listar exactamente esos 3 (validate lo exige; codegen los emite).  
No es por topic; la misma Tableflow API key opera todos los enables del cluster.
