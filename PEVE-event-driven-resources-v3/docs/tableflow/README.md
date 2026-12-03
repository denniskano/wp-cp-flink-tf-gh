# Tableflow (BYOS)

Materializa topics Kafka como Iceberg/Delta en **storage del banco** y publica metadata a catálogos externos.

## Índice

| Doc | Contenido |
|---|---|
| [checklist.md](checklist.md) | Orden de deploy |
| [contrato.md](contrato.md) | Layout cluster vs CODAPP, YAML |
| [vault-y-rbac.md](vault-y-rbac.md) | SA, API key, roles |
| [catalogos.md](catalogos.md) | Glue, Unity, Snowflake OC, Gravitino |
| [costos.md](costos.md) | Factura Confluent + ADLS; límites de la calculadora |
| [limitaciones.md](limitaciones.md) | Región, DR, esquema, baja del lake |
| [mejoras-pendientes.md](mejoras-pendientes.md) | Peer review: SA desde YAML RBAC; secrets de catálogo |
| [**Tableflow-cost-calculator-MEJORADO.xlsx**](Tableflow-cost-calculator-MEJORADO.xlsx) | Combos, tarifas por cluster y referencias auditadas. La hoja `06_REVISION` lista cada fórmula que estaba cruzada |
| [Tableflow-cost-calculator.xlsx](Tableflow-cost-calculator.xlsx) | Versión anterior (referencia) |

## Reglas fijas

- Solo **BYOS** (storage del banco, misma región que el cluster). No Confluent-managed storage.  
- Catálogo + provider-integration = **`clusters/{cluster}/`**, no bajo CODAPP.  
- Enable por topic = **`{CODAPP}/{env}/tableflow/cc-tableflow.yaml`**.  
- PEVE es un CODAPP más; no es el folder del cluster.  
- Un Tableflow por topic; dual format OK (se factura una vez); catálogo no se elige por topic.  
- Evolución de esquema: solo backward-transitive. Ver [limitaciones.md](limitaciones.md).  
- Deshabilitar un topic borra la tabla en el lake de forma asíncrona.
