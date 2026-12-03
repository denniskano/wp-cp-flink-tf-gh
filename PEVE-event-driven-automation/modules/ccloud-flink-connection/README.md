# ccloud-flink-connection

El HCL lo genera `stacks/flink-connections` (codegen), no un módulo `for_each` en este directorio. Esta carpeta es solo referencia / placeholder.

Recurso Terraform: `confluent_flink_connection`.

**Types soportados hoy** (api_key en el codegen + `validate-yaml.sh`):

`OPENAI` · `AZUREML` · `AZUREOPENAI` · `GOOGLEAI` · `ELASTIC` · `PINECONE`

Otros tipos de Confluent (BEDROCK, VERTEXAI, MONGODB, …) **no** están cableados: el validador los rechaza. Ampliar implica templates/secrets distintos, no solo el YAML.

Las keys del provider salen de Vault (`provider-secret` en el YAML). En SQL se usa el `connection-name`.

Doc apps: `PEVE-stream-processing-resources-v2/docs/connections/`.
