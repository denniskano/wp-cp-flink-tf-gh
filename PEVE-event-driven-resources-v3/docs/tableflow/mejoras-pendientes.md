# Mejoras peer review — estado

| # | Tema | Estado |
|---|---|---|
| 3 | Sample glue en Azure | Hecho (`catalog_integrations: []` + validate PI aws) |
| 4 | Colisión `safe()` | Hecho (validate topics/cluster) |
| 5 | SA desde YAML RBAC | Hecho (workflows resuelven `service-account` → Vault + TF) |
| 6 | `CLUSTER` en topics | Hecho |
| 7 | `catalog_secrets` fuera de `GITHUB_ENV` | Hecho (archivo temp umask 077 en plan/apply) |
| 8 | Charset `display-name` | Hecho |
| Low | Header / action / Validate User | Hecho |

Pendiente ops: confirmar ownership de `AK_*_CRMAN_COMPPOOL_01` vs SA Tableflow (ver vault-y-rbac.md).  
`roles:` ya es contrato enforceable en validate (lista exacta de 3).  
Provider floor `>= 2.87.0` (biglake y GCS; unity sigue desde 2.64). Assigner CRN interpola `${data.…id}`; validate endurece charset HCL.
