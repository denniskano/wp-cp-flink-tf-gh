# Prerrequisitos para habilitar Tableflow

Para el equipo de la aplicación, antes de pedir el enable. Si falta uno de los tres primeros, el workflow de topics no debe correr.

Diagramas: [prerrequisitos.drawio](prerrequisitos.drawio) / [prerrequisitos.png](prerrequisitos.png) y [flujo.drawio](flujo.drawio) / [flujo.png](flujo.png).

![Antes de habilitar Tableflow](prerrequisitos.png)

## 1. Topics listos

Lo hace el equipo, con el alta normal de eda-core. El YAML suelto `{CODAPP}/{env}/{caso}/topics/{nombre}.yaml` no despliega el topic.

- El topic ya existe en el cluster del entorno.
- Key y value tienen schema en Schema Registry. Un topic sin schema no se materializa.
- Compatibilidad `BACKWARD_TRANSITIVE` y política `LOGICAL` en esos subjects. El detalle de qué cambio suspende la tabla está en [limitaciones.md](limitaciones.md).

## 2. Destino listo

Lo prepara el equipo en el cloud del cluster. Tableflow no crea el storage.

| Cloud | Qué tiene que existir |
|---|---|
| Azure | Storage account ADLS Gen2 (hierarchical namespace habilitado), en la misma región que el cluster, y un container **vacío** |
| AWS | Bucket S3 vacío, en la misma región |
| GCP | Bucket GCS vacío, en la misma región (o dual-region que incluya la del cluster; multi-region no sirve) |

- Objetos previos en el container o bucket pueden impedir el arranque o perderse al inicializar.
- Habilitado el topic, no se cambia de storage account, container o bucket.
- El costo de ese storage lo paga el banco, no sale en la factura de Tableflow. Ver [costos.md](costos.md).
- El `provider-integration` del YAML tiene que ser de esa misma nube. Lo despliega PEVE en el cluster; el equipo lo referencia, no lo crea.

## 3. Private Link listo

El cluster Dedicated no llega al storage por internet. El YAML del topic no tiene campos de red.

PEVE deja un **Egress Private Link Gateway** por entorno y región (no uno por aplicación). Para el storage de esta aplicación tienen que estar listos, y aprobados, los accesos de ese gateway:

- **Azure:** dos access points del mismo storage account, sub-recursos `blob` y `dfs`, más el DNS. Los dos quedan pendientes en el storage hasta que alguien del equipo (o de la suscripción) los aprueba. Sin los dos, Tableflow no escribe.
- **AWS y GCP:** el endpoint de egreso equivalente hacia el bucket, en Ready, antes del apply.

El service principal del provider integration necesita permiso de lectura y escritura sobre ese storage (`Storage Blob Data Contributor` y `Reader` en Azure). Lo concede el equipo dueño del storage cuando PEVE pasa el principal.

Tableflow en Azure no publica el Iceberg REST Catalog por red privada. Quien consulta la tabla entra por el catálogo externo (Unity, Glue, Lakehouse) o por un camino de red propio hasta el storage.

## 4. Recién entonces, el enable

Con los tres puntos anteriores cerrados:

1. PEVE ya desplegó provider integration, catálogo y el SA de Tableflow del cluster. Ver [checklist.md](checklist.md).
2. El equipo agrega el topic en `{CODAPP}/{env}/tableflow/cc-tableflow.yaml`. Ejemplos por nube en [contrato.md](contrato.md).
3. Se pide el workflow de topics (`plan-apply`). No hay workflow de destroy: quitar el topic del YAML y volver a aplicar lo deshabilita y borra la tabla en el lake.

## Cómo se lee después

![Del topic a la consulta](flujo.png)

Tableflow lee el topic, escribe los archivos en el storage del banco y publica en el catálogo solo el nombre, las columnas y la ruta. Databricks, BigQuery o Snowflake descubren la tabla en el catálogo y leen los archivos del storage. La tabla es de solo lectura.
