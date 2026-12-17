# Checklist Tableflow

Antes de esta lista, el equipo cierra [prerrequisitos.md](prerrequisitos.md): topic desplegado, destino vacío en la misma región, y Private Link aprobado hacia ese storage.

1. Topic existe (eda-core). Key y value con esquema. Subjects en `BACKWARD_TRANSITIVE` + política `LOGICAL` ([limitaciones.md](limitaciones.md)).  
2. Provider integration BYOS creado en Confluent + IAM al storage. Storage account/bucket en la **misma región** que el cluster, container vacío. No se puede cambiar después. Egress Private Link Gateway del entorno, con los access points de ese storage en Ready.  
3. YAML cluster: `clusters/{cluster}/{env}/tableflow/` (provider + catalog) y `security/cc-tableflow-rbac-*.yaml`.  
4. SA Tableflow + **Tableflow API key** en Vault (unity/snowflake: `…/tableflow/catalogs/{display-name}`). `aws_glue` y `biglake` no usan ese path: se autentican con el provider integration.  
5. Workflow **cluster** `deploy-tableflow-cluster-*` (`CLUSTER`, plan-apply).  
6. YAML app: `{CODAPP}/{env}/tableflow/cc-tableflow.yaml` (solo BYOS; dual `[ICEBERG, DELTA]` OK).  
7. Workflow **topics** `deploy-tableflow-topics-*` con `CODAPP`.  
8. Verificar sync en catálogo (Glue / Unity / Lakehouse de Google / …).  
9. Baja: editar YAML + plan-apply (sin destroy). **Borra la tabla en el storage BYOS** de forma asíncrona (retención de snapshots). No es solo metadata.

Rama workflow: `automation-v3-flink-stream-processing`. YAML desde `master` del resources-v3.  
IAC: `PEVE-event-driven-automation` (`stacks/tableflow`, `iac_ref` si aún no está en master).
