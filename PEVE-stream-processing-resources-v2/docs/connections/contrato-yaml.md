# Contrato YAML — connections

## Layout

```text
{CODAPP}/
  desa|cert|prod/
    connections/
      cc-flink-connections.yaml   # nombre fijo, obligatorio
      README.md                   # opcional
```

| Carpeta YAML | State Azure (`…/tf-flink-conn.tfstate`) | Vault `env_hv` |
|---|---|---|
| `desa` | `dev/...` | `dev` |
| `cert` | `cert/...` | `cert` |
| `prod` | `prod/...` | `prod` |

Ejemplo: [`PEVE/desa/connections/`](../../PEVE/desa/connections/).  
Partner: mismo layout bajo `{CODAPP}-PARTNER/...` (input workflow `XXXX-PARTNER`).

Un solo archivo: **`cc-flink-connections.yaml`**. Otros `.yaml` en esa carpeta fallan la validación.

## Shape

```yaml
connections:
  - connection-name: azureopenai-embed-des   # único; lo usa el SQL
    type: AZUREOPENAI
    endpoint: "https://<resource>.openai.azure.com/openai/deployments/<dep>/embeddings?api-version=2024-06-01"
    compute-pool: CP_AZC_EU2_DES_PEVE_01       # display_name del pool ya provisionado
    provider-secret: AZUREOPENAI_EMBED_API_KEY # nombre en Vault (no el valor)
```

| Campo | Regla |
|---|---|
| `connection-name` | Único. Solo letras, dígitos, `-` y `_` (recomendado `^[a-zA-Z0-9][a-zA-Z0-9_-]*$`). Preferir `kebab-case`. Evitar colisiones al sanitizar (`my-conn` vs `my_conn`). Sin `.`, espacios ni `@`. |
| `type` | Solo: `OPENAI`, `AZUREML`, `AZUREOPENAI`, `GOOGLEAI`, `ELASTIC`, `PINECONE` (api_key). BEDROCK / VERTEXAI / etc. **no** están en este stack. |
| `endpoint` | URL HTTPS del provider / deployment. Sin secretos. |
| `compute-pool` | Debe existir (stack pools). Mismo display name. |
| `provider-secret` | Nombre del secret en Vault. **Nunca** la API key en el YAML. |

Key Terraform = `connection-name` (guiones → `_`, minúsculas).

## Qué no va aquí

- API keys / tokens → [vault.md](vault.md)  
- SQL / models / statements → carpeta del pipeline  
- Definición del compute pool → `compute-pool/`  
- Topics / schemas → resources-v3  

Lista vacía válida: `connections: []` (baja total; ver [ciclo de vida](deploy-y-ciclo-de-vida.md)).
