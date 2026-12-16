# PEVE-stream-processing-resources-v2

YAML de **Flink** para apps CODAPP (4 letras): compute pools, **connections (AI)** y statements (DDL/DML + RBAC del SA de ejecución).

No hay Terraform ni workflows aquí: solo lo que el equipo de aplicación versiona y sube.

## Repos

| Repo | Rol |
|---|---|
| **PEVE-event-driven-automation** | Terraform (`flink-compute-pool`, `flink-connections`, `flink-statements`) |
| **PEVE-event-driven-resources-v2** | Workflows `deploy-compute-pools-*`, `deploy-flink-connections-*`, `deploy-flink-statements-*` |
| **PEVE-stream-processing-resources-v2** (este) | YAML Flink por `{CODAPP}/{env}/…` |
| **PEVE-event-driven-resources-v3** | Topics, schemas, SA (antes de statements) |
| **PEVE-kafka-connect-resources-v1** | YAML Connect (otro contrato) |

El workflow clona este repo a `./externo` y genera el HCL con `gen_*_dinamic.sh`.

## Layout (CODAPP)

```
{CODAPP}/
  desa|cert|prod/
    compute-pool/cc-compute-pools.yaml
    connections/cc-flink-connections.yaml    # AI: CREATE MODEL / AI_*
    {pipeline}/
      security/
      statement/ddl/*.yaml
      statement/dml/*.yaml
```

Algunos partners aún usan `ccloud-flink/{env}/…` para pools; el contrato activo de workflows DESA apunta a `{CODAPP}/{env}/…`.

## Contrato rápido

**Pools:** `compute_pools[].{cloud,region,max_cfu,pool_name}`. Key = `pool_name`.

**Connections (AI):** un archivo fijo `cc-flink-connections.yaml`. Guía: **[docs/connections/](docs/connections/)** (checklist CODAPP, Vault, deploy, ejemplos).

**Statements:** `statement-name`, `flink-compute-pool`, `service-account`, `api-key`, `statement` (SQL). `stopped` opcional. Key = `statement-name`.

**Security:** shape Connect (`cluster.cc.rbac`) + `resource_type: compute-pool` (`FlinkDeveloper`).

Secretos solo en Vault. No en el YAML.

## Orden de deploy (AI)

1. Pool → 2. **Connections** → 3. Statements con `CREATE MODEL` / `AI_*`.

Connections: solo action **`plan-apply`** (alta/cambio/baja = editar el YAML; no hay `destroy`).

## Validación

GHA corre `stacks/flink-*/scripts/validate-yaml.sh` del IAC **antes** de Terraform. No hay JSON Schema Flink todavía.

## Operación

Índice: [docs/README.md](docs/README.md)

- Connections AI: [docs/connections/](docs/connections/)
- Flink con IA (cobro y uso): [docs/flink-ia.md](docs/flink-ia.md)
- Streaming Agents (ejemplo, fuera del path de deploy): [docs/streaming-agents/](docs/streaming-agents/)
- Joins y tipo de resultado (error "does not support consuming update and delete changes"): [docs/JOINS-Y-RESULTADO.md](docs/JOINS-Y-RESULTADO.md)
- Evolución de schema: [docs/SCHEMA-EVOLUTION.md](docs/SCHEMA-EVOLUTION.md)
- `FAILED` / Resume / DLQ: [docs/ERROR-HANDLING.md](docs/ERROR-HANDLING.md)
