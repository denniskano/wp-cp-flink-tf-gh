# Ejemplos — connections

Fixture en repo (DESA): [`PEVE/desa/connections/cc-flink-connections.yaml`](../../PEVE/desa/connections/cc-flink-connections.yaml).

## 1) Embedding Azure OpenAI (DESA)

```yaml
connections:
  - connection-name: azureopenai-embed-des
    type: AZUREOPENAI
    endpoint: "https://mi-recurso.openai.azure.com/openai/deployments/text-embedding-3-small/embeddings?api-version=2024-06-01"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: AZUREOPENAI_EMBED_API_KEY
```

Vault: `peve/kv2/data/dev/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY` → `secret`.

SQL (statements): `CREATE MODEL … WITH (… CONNECTION = 'azureopenai-embed-des' …)` o `AI_*` según Confluent.

## 2) OpenAI + Pinecone (mismo CODAPP / DESA)

```yaml
connections:
  - connection-name: openai-embed-des
    type: OPENAI
    endpoint: "https://api.openai.com/v1/embeddings"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: OPENAI_EMBED_API_KEY
  - connection-name: pinecone-idx-des
    type: PINECONE
    endpoint: "https://<index>.svc.<region>.pinecone.io"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: PINECONE_API_KEY
```

Dos secrets en Vault. Mismo pool o pools distintos si ya existen.

## 3) CERT (misma app)

Archivo: `{CODAPP}/cert/connections/cc-flink-connections.yaml`

```yaml
connections:
  - connection-name: azureopenai-embed-cert
    type: AZUREOPENAI
    endpoint: "https://mi-recurso-cert.openai.azure.com/openai/deployments/text-embedding-3-small/embeddings?api-version=2024-06-01"
    compute-pool: CP_AZC_EU2_CER_PEVE_01
    provider-secret: AZUREOPENAI_EMBED_API_KEY
```

Vault: `cos/kv2/data/cert/peve/ccloud/flink-connections/AZUREOPENAI_EMBED_API_KEY`.  
Workflow: `Deploy Flink Connections-Cert-2.0`.

## 4) PROD

Archivo: `{CODAPP}/prod/connections/cc-flink-connections.yaml` — misma forma; pool y endpoint de prod.  
Vault: `cos/kv2/data/prod/peve/ccloud/flink-connections/…`.  
Workflow: `Deploy Flink Connections-Prod-2.0`.

## 5) Partner

Input `CODAPP=XXXX-PARTNER`. YAML bajo `{CODAPP}-PARTNER/{env}/connections/` según la convención del repo.

## 6) Baja total

```yaml
connections: []
```

Mantener el archivo; merge a `master`; `plan-apply`. Ver [ciclo de vida](deploy-y-ciclo-de-vida.md).
