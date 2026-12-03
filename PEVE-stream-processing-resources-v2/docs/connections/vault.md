# Vault — secrets de connections

Obligatorio **antes** del `plan-apply`. El workflow arma `TF_VAR_connection_secrets` desde Vault; si falta el secret, el job falla.

## Path completo

```text
{mount}/kv2/data/{env_hv}/peve/ccloud/flink-connections/{provider-secret}
  field: secret
```

`{provider-secret}` = valor del campo `provider-secret` en el YAML (no el `connection-name`).

| Carpeta YAML | `env_hv` | mount típico | Ejemplo path |
|---|---|---|---|
| `desa` | `dev` | `peve` | `peve/kv2/data/dev/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY` |
| `cert` | `cert` | `cos` | `cos/kv2/data/cert/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY` |
| `prod` | `prod` | `cos` | `cos/kv2/data/prod/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY` |

El field debe llamarse **`secret`** y contener la API key del provider.

## Notas

- Una connection = un secret (salvo que varias reutilicen el mismo `provider-secret` a propósito).  
- OpenAI + Pinecone → dos paths si los `provider-secret` son distintos.  
- Rotar la key: actualizar Vault y volver a correr `plan-apply` (Terraform recibe el valor nuevo vía `TF_VAR_connection_secrets`).

Siguiente: [deploy y ciclo de vida](deploy-y-ciclo-de-vida.md).
