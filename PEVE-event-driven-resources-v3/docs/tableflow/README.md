# Tableflow (BYOS)

Materializa topics Kafka como Iceberg/Delta en **storage del banco** y publica metadata a catálogos externos.

## Índice

| Doc | Contenido |
|---|---|
| [prerrequisitos.md](prerrequisitos.md) | Qué tiene que estar listo: topics, destino y Private Link. Diagramas en draw.io |
| [checklist.md](checklist.md) | Orden de deploy |
| [contrato.md](contrato.md) | Layout cluster vs CODAPP, YAML |
| [rbac-y-vault.md](rbac-y-vault.md) | SA, API key, roles |
| [catalogos.md](catalogos.md) | Glue, Unity, Lakehouse de Google, Snowflake OC, Gravitino. Incluye el ejemplo de `azc-peve-transaction` en Unity Catalog |
| [costos.md](costos.md) | Qué cobra Confluent y qué queda fuera; uso de la calculadora |
| [limitaciones.md](limitaciones.md) | Región, DR, esquema, baja del lake |
| [mejoras-pendientes.md](mejoras-pendientes.md) | Peer review: SA desde YAML RBAC; secrets de catálogo |
| [Calculadora de Tableflow (Excel)](Tableflow-cost-calculator.xlsx) | Estimación para negociación: se llenan destino, meses y los topics, y se ve el costo del primer mes, de cada mes siguiente y del periodo. Tarifas de la tabla 9 del contrato (vigente 2026-07-24 a 2029-07-23), en una hoja protegida |
| [Calculadora de Tableflow (HTML)](tableflow-calculator.html) | Mismo modelo que el Excel, en el navegador. Abrir el archivo; sin dependencias |

## Reglas fijas

- Solo **BYOS** (storage del banco, misma región que el cluster). No Confluent-managed storage.  
- Catálogo + provider-integration = **`clusters/{cluster}/`**, no bajo CODAPP.  
- Enable por topic = **`{CODAPP}/{env}/tableflow/cc-tableflow.yaml`**.  
- PEVE es un CODAPP más; no es el folder del cluster.  
- Un Tableflow por topic; dual format OK (se factura una vez); catálogo no se elige por topic.  
- Evolución de esquema: solo backward-transitive. Ver [limitaciones.md](limitaciones.md).  
- Deshabilitar un topic borra la tabla en el lake de forma asíncrona.
