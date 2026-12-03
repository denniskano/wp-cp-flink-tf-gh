# Flink con IA

Cómo lo cobra Confluent y cómo encaja en el banco. Streaming Agents: [streaming-agents/](streaming-agents/).

Fuentes (dic-2026): [pricing](https://www.confluent.io/pricing/), [billing Flink](https://docs.confluent.io/cloud/current/billing/dimensions/flink.html), [Managed Model Inference](https://www.confluent.io/blog/managed-model-inference/), [CREATE MODEL](https://docs.confluent.io/cloud/current/flink/reference/statements/create-model.html). Las tarifas de token de esta nota salen de un agregador de la página de pricing, no de un quote BCP. Confirmar región y precio antes de un piloto.

## Dos líneas en la factura

| Línea | Qué es | Cómo se limita |
|---|---|---|
| CFU | Cómputo del statement. Mínimo 1 CFU-minuto mientras corre. El pool no se cobra por tamaño: se cobra el uso. | `MAX_CFU` del pool rechaza statements nuevos al tope. No se puede bajar el `MAX_CFU` inicial. Un Baseline CFU cobra ese mínimo aunque el statement esté idle. |
| Tokens | Inferencia. Input y output por millón de tokens, aparte del CFU. | Presupuesto mensual (CLI) alerta al 50 / 90 / 100 %. **No corta** el gasto: la inferencia sigue después del 100 %. |

Leer y escribir Kafka desde Flink no agrega un meter de red de Flink; el tráfico Kafka se cobra como networking del cluster. Llamadas a tablas externas o UDF con red salen como External Data Transfer. El metering de UDF externa empieza el 1 de diciembre de 2026 00:00 UTC.

## Dos formas de llamar un modelo

| | External (`CREATE MODEL` + connection) | Managed (`provider = confluent`) |
|---|---|---|
| Credencial | La del banco, en Vault. Este repo: [connections/](connections/). | Ninguna. Se llama el modelo por nombre (`SHOW MODELS`). |
| Quién factura el token | El proveedor (Azure OpenAI, etc.). Confluent cobra el CFU. | Confluent, al precio del proveedor, sin markup. Línea propia en la factura, más el CFU del statement. |
| En este stack | Sí. Tipos de connection: `OPENAI`, `AZUREOPENAI`, `AZUREML`, `GOOGLEAI`, `ELASTIC`, `PINECONE`. | El SQL existe. No pasa por `cc-flink-connections.yaml`. Solo en regiones donde el modelo está publicado. En Azure los de la lista publicada son GPT y embeddings de OpenAI. |

`AI_COMPLETE` y `AI_EMBEDDING` son funciones sobre un modelo ya creado. Un Streaming Agent es otra capa: `CREATE AGENT` + `AI_RUN_AGENT`, con prompt, tope de iteraciones y, si hace falta, tools. Se cobra igual: CFU del statement + tokens de cada llamada. Tools MCP o UDF agregan External Data Transfer.

Ejemplo de orden de magnitud, no un quote. 1 millón de eventos al mes, ~300 tokens de entrada y ~100 de salida:

| Modelo (lista publicada) | USD / mes solo tokens |
|---|---|
| Amazon Nova Micro | ~25 |
| Claude Haiku 4.5 | ~800 |
| Claude Sonnet 4.6 | ~2,400 |
| GPT-5.4 | ~2,250 |

Nova está en la lista de AWS, no en la de Azure. En PEVE (Azure) el managed equivalente barato es un GPT mini/nano, si `SHOW MODELS` lo muestra en la región del pool.

## En el banco

Lo que ya hay en Flink es regla determinística (filtros, ventanas, el statement de eventos con scope `fraud` en `flink-v1`). La IA no reemplaza esa regla.

Encaja como paso **después** de la regla, sobre un resumen ya recortado:

- Clasificar o resumir alertas para que un analista vea menos casos. El agente no bloquea ni aprueba.
- Clasificar texto libre de un canal y escribir otro topic.
- Embeddings para buscar casos parecidos a fraudes ya confirmados.

No encaja en la decisión en línea (score de fraude, autorización). Ahí la latencia y la variabilidad de un LLM no sirven; si hace falta un modelo, es uno propio por External, no un token por transacción.

Antes de un piloto:

- El prompt no lleva PAN, CIC ni identificador de cliente. El campo que entra al modelo es un resumen ya enmascarado.
- External manda ese texto al endpoint de Azure OpenAI del banco. Managed lo manda al modelo del cloud de la región del pool. Definir cuál de los dos acepta seguridad.
- Guardar en el topic de salida el id del evento, la respuesta y el nombre del modelo. Tableflow puede materializar ese topic (BYOS) para auditoría.
- `MAX_CFU` y un presupuesto de tokens por ambiente, sabiendo que el presupuesto no apaga el statement.
- Subjects que alimentan la salida: `BACKWARD_TRANSITIVE` + `LOGICAL` si el topic va a Tableflow.
