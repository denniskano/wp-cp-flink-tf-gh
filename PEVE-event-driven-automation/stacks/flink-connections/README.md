# flink-connections

Connections de Flink AI (Azure OpenAI, OpenAI, etc.) a nivel `{CODAPP}/{env}/connections/`.

Si el SQL usa `CREATE MODEL` / `AI_*`, la connection debe existir **antes** que el statement.

**Doc apps (CODAPP):** `PEVE-stream-processing-resources-v2/docs/connections/`  
(checklist, contrato, Vault con mount, deploy CI/CD, ejemplos).

## Codegen

- `scripts/gen_conn_flink_dinamic.sh` → `conn_flink.tf`, `data_cp_flink.tf`, `data_sa_flink.tf` (no se commitean)
- Templates en `templates/`

## YAML

Archivo fijo: `cc-flink-connections.yaml`

```yaml
connections:
  - connection-name: azureopenai-embed-des
    type: AZUREOPENAI
    endpoint: "https://<resource>.openai.azure.com/openai/deployments/<dep>/embeddings?api-version=2024-06-01"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: AZUREOPENAI_EMBED_API_KEY
```

| Campo | Origen |
|---|---|
| `connection-name` | Display name en Confluent / SQL. Charset seguro: letras, dígitos, `-`, `_` |
| `type` | `OPENAI` \| `AZUREML` \| `AZUREOPENAI` \| `GOOGLEAI` \| `ELASTIC` \| `PINECONE` |
| `endpoint` | URL del provider |
| `compute-pool` | Debe existir (stack flink-compute-pool) |
| `provider-secret` | Nombre del secret en Vault (ver abajo) |

API key del LLM: **Vault**, no YAML.  
Flink API key / SA / REST: variables del workflow (`SERVICE_ACCOUNT`, `API_KEY_FLINK`, `FLINK_PRIVATE_REST_ENDPOINT`).

## Ciclo de vida (sin destroy)

Solo `plan-apply`. Alta / cambio / baja = editar el YAML:

| Cambio | Qué hacer |
|---|---|
| Alta | Agregar ítem + secret en Vault → workflow |
| Cambio | Editar ítem → workflow (puede recrear) |
| Baja | Quitar ítem → workflow |
| Baja total | `connections: []` (mantener el archivo) → workflow |

## State

| Carpeta YAML | Container | Key |
|---|---|---|
| `desa` | `tf-flink-conn-dev` | `dev/{CODAPP}/ccloud-flink/connections/tf-flink-conn.tfstate` |
| `cert` | `tf-flink-conn-cert` | `cert/{CODAPP}/ccloud-flink/connections/tf-flink-conn.tfstate` |
| `prod` | `tf-flink-conn-prod` | `prod/{CODAPP}/ccloud-flink/connections/tf-flink-conn.tfstate` |

## Vault

Path completo (mismo contrato que la doc apps):

```text
{mount}/kv2/data/{env_hv}/peve/ccloud/flink-connections/{provider-secret}
  field: secret
```

| Carpeta YAML | `env_hv` | mount |
|---|---|---|
| `desa` | `dev` | `peve` |
| `cert` | `cert` | `cos` |
| `prod` | `prod` | `cos` |

Ejemplo DESA: `peve/kv2/data/dev/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY`.
