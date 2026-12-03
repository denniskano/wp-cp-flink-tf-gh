# Streaming Agents (ejemplo, no se despliega)

Un Streaming Agent es un statement Flink: `CREATE AGENT` y luego `AI_RUN_AGENT` sobre un topic. No es un recurso de `PEVE-event-driven-resources-v3` (ahí van topics y schemas). El workflow `deploy-flink-statements-*` solo lee `{CODAPP}/{env}/{pipeline}/statement/`. **Estos YAML están bajo `docs/` a propósito** para que un `plan-apply` no los cree.

Producto: [Create and Run Streaming Agents](https://docs.confluent.io/cloud/current/ai/streaming-agents/create-and-run-streaming-agents.html), [CREATE AGENT](https://docs.confluent.io/cloud/current/flink/reference/statements/create-agent.html). Costos: [../flink-ia.md](../flink-ia.md).

## Qué hace el ejemplo

Triage de una alerta que **ya** disparó una regla. El modelo solo ve `resumen_sin_pii`. No hay tools: el stack de connections no crea `mcp_server`, y una tool de función exige un JAR subido a Confluent, que este repo no versiona. `max_iterations` queda en 3.

Orden si algún día se promueve a pipeline:

1. Topics de entrada y salida en resources-v3 (key y value con esquema).
2. Compute pool.
3. Connection `AZUREOPENAI` en `{CODAPP}/{env}/connections/cc-flink-connections.yaml` + secret en Vault. Snippet en [ejemplo/connection.yaml](ejemplo/connection.yaml). No uses Managed Model salvo que `SHOW MODELS` liste el modelo en la región del pool.
4. Copiar los tres statements a `{CODAPP}/{env}/{pipeline}/statement/…`, reemplazar SA, API key y pool, dejar `stopped: true` hasta el primer plan.
5. Workflow de statements con ese `pipeline_flink`.

El `display_name` de la connection es el `connection-name` del YAML. El SQL lo referencia ahí. La API key no va en el statement.

## Archivos

| Archivo | Statement |
|---|---|
| [ejemplo/connection.yaml](ejemplo/connection.yaml) | Fragmento para `cc-flink-connections.yaml` (no está en el fixture de DESA) |
| [ejemplo/01-create-model.yaml](ejemplo/01-create-model.yaml) | `CREATE MODEL` text generation |
| [ejemplo/02-create-agent.yaml](ejemplo/02-create-agent.yaml) | `CREATE AGENT` |
| [ejemplo/03-run-agent.yaml](ejemplo/03-run-agent.yaml) | `INSERT` + `AI_RUN_AGENT` |

`AI_RUN_AGENT(agente, mensaje, id)` agrega la columna `response`. Un cuarto argumento opcional es el nombre de una system table para ver los pasos del agente.
