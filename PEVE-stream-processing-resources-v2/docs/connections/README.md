# Flink connections (AI)

Connections de Confluent Cloud Flink hacia providers de AI / vector DB  
(`CREATE CONNECTION` / `CREATE MODEL` / `AI_EMBEDDING` / `AI_COMPLETE` / vector search).

Este repo solo guarda el **YAML**. Terraform y workflows viven en otros repos.

**Primera vez:** [checklist-codapp.md](checklist-codapp.md).

## Índice

| Doc | Contenido |
|---|---|
| [checklist-codapp.md](checklist-codapp.md) | Pasos para una app nueva |
| [contrato-yaml.md](contrato-yaml.md) | Layout, campos, charset, tipos, `desa`→`dev` |
| [vault.md](vault.md) | Paths Vault por ambiente (mount + `env_hv`) |
| [deploy-y-ciclo-de-vida.md](deploy-y-ciclo-de-vida.md) | Rama, master YAML, CI/CD, alta/cambio/baja |
| [ejemplos.md](ejemplos.md) | DESA / CERT / PROD / partner / baja total |
| [errores.md](errores.md) | Síntomas frecuentes |

## Cuándo lo necesitas

| Casuística | ¿Connections? |
|---|---|
| SQL Flink sin AI (joins, ventanas, DDL/DML “clásico”) | No |
| `CREATE MODEL` / `AI_EMBEDDING` / `AI_COMPLETE` / vector search | **Sí**, antes del statement |
| Streaming Agent con modelo external (`CREATE AGENT`) | **Sí**, la connection del modelo. El agente es un statement. Ver [streaming-agents/](../streaming-agents/) |
| Managed Model Inference (`provider = confluent`) | No. Sin connection. Ver [flink-ia.md](../flink-ia.md) |
| Solo topics / schemas / SA | No — `PEVE-event-driven-resources-v3` |
| Solo compute pool | No — carpeta `compute-pool/` |

## Orden de deploy

1. Topics / SA / RBAC (resources-v3) si aplica  
2. Compute pool (`deploy-compute-pools-*`)  
3. **Connections** (`deploy-flink-connections-*`)  
4. Statements con SQL AI (`deploy-flink-statements-*`)

## Referencias

- Ejemplo: [`PEVE/desa/connections/`](../../PEVE/desa/connections/)
- Stack IAC: `PEVE-event-driven-automation/stacks/flink-connections/`
- Workflows: `PEVE-event-driven-resources-v2/.github/workflows/deploy-flink-connections-*-2-0.yml`
- Confluent: [Flink AI / connections](https://docs.confluent.io/cloud/current/flink/concepts/ai.html)
