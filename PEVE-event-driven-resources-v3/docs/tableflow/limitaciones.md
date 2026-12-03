# Limitaciones Tableflow (BYOS)

Siempre storage externo del banco. Confluent Managed Storage no es una opción de este diseño: un cluster con red privada igual exige BYOS, y el sync a catálogos externos (Glue, Unity, Snowflake Open Catalog) solo publica topics en custom storage.

Referencias (dic-2026): [overview](https://docs.confluent.io/cloud/current/topics/tableflow/overview.html), [storage](https://docs.confluent.io/cloud/current/topics/tableflow/concepts/tableflow-storage.html), [schemas](https://docs.confluent.io/cloud/current/topics/tableflow/concepts/tableflow-schemas.html), [schema evolution / LOGICAL](https://docs.confluent.io/cloud/current/sr/fundamentals/schema-evolution.html).

## Storage

- La storage account (Azure), el bucket S3 o el bucket GCS tiene que estar en la **misma región** que el cluster Kafka. Tableflow no escribe cross-region.
- GCS permite un bucket **dual-region** si una de las dos regiones es la del cluster, y rechaza buckets multi-region. PEVE en Azure no usa esa excepción: la storage account es single-region, alineada al cluster (p. ej. `azure_eu2`).
- Empezar con el container **vacío**. Objetos previos pueden impedir el arranque o perderse en la inicialización.
- Tableflow es dueño de los archivos que escribe. No borrarlos ni editarlos a mano: corrompe la tabla o suspende Tableflow.
- Habilitado el topic, **no se puede cambiar** de storage account, container o bucket, ni pasar a Confluent Managed Storage.
- Varios topics pueden compartir el mismo storage y el mismo provider integration.
- Cifrado del lake (CMK, claves de la storage account) es del cloud. Vault en este repo guarda la API key de Tableflow y secretos de catálogo, no la llave del dato.

### Baja

Quitar el topic del YAML (`tableflow_topics: []` o borrar la entrada) y hacer plan-apply **deshabilita** Tableflow. Confluent borra la tabla en el storage BYOS de forma **asíncrona**, según la retención de snapshots. No es un cambio solo de metadata.

Snapshots: mínimo 10, máximo 100. No es configurable.

### Frescura

Un registro producido al topic suele poder consultarse en la tabla unos **5 minutos** después. Topics de mucho throughput commitean antes, cuando acumulan suficientes datos.

## Región y DR

Tableflow **no es multiregión**. Una habilitación = un cluster + un storage en esa región. No replica la tabla Iceberg/Delta a otra región.

No hay anuncio público de Tableflow multiregión en los releases revisados hasta Q4 2026 (GCP/BigQuery, Private Iceberg REST Catalog, upsert a mayor escala). Eso no promete que no exista después; no está en el roadmap publicado.

Si hace falta otra región:

1. **Cluster Linking** del topic a un cluster en la región destino y un Tableflow BYOS ahí, con su storage en esa región. Duplica topic-hours y GB processed (el destino vuelve a materializar). El costo de Cluster Linking no está en la calculadora.
2. **Replicar la tabla ya escrita** con una herramienta del cloud. En AWS, S3 Tables replica Iceberg cross-region. En ADLS Gen2 hay que confirmar con el equipo de plataforma un mecanismo equivalente; este repo no lo automatiza.

Leer la tabla desde Databricks o Snowflake en otra región no convierte a Tableflow en multiregión: el dato sigue en un solo storage y el egress lo paga el banco.

## Esquema

Tableflow lee el esquema en Schema Registry y define las columnas. La tabla es de solo lectura: el lake no evoluciona el esquema. El cambio nace en el schema del topic y Tableflow lo aplica al materializar.

Key y value tienen que tener esquema. Topics schemaless no sirven. En append, los campos de la key son columnas más de la tabla. Headers van como `MAP<VARCHAR, VARBINARY>`.

Al habilitar un topic existente usa el esquema vigente y lee el log desde el principio (hace falta retención suficiente para ese backfill).

### Cambios que sí aplica

Solo evolución **backward-transitive**:

- Campo nuevo **opcional**, default `null`. Otro default no está soportado. Filas viejas quedan `null`.
- Ensanchar tipo: `int` → `long`, `float` → `double`, o subir la precisión de un `Decimal` sin cambiar la escala.

Esos cambios se reflejan en Iceberg y, si el topic también está en Delta, en las dos tablas. El catálogo publica la metadata nueva. No hay fee extra por evolucionar.

### Cambios que suspenden la materialización

Si el registro no cumple esas reglas, Tableflow **suspende la materialización de ese topic**. Kafka sigue aceptando eventos. Dejan de publicarse snapshots nuevos. La doc no describe un runbook de resume en este repo: hay que corregir el esquema (o dejar de producir la versión incompatible) y revisar el estado del topic en Confluent.

`BACKWARD` en Schema Registry protege consumidores Kafka y **puede aceptar** un cambio que Tableflow rechaza. Ejemplo: borrar un campo es backward para Kafka y suspende la tabla.

No soportado:

- Borrar una columna, aunque sea opcional.
- Renombrar un campo, incluidos `aliases` de Avro (Schema Registry lo ve como borrar + agregar).
- Campo obligatorio, o pasar un campo de nullable a no nullable.
- Cualquier cambio de esquema de la **key** (append y upsert).
- Agregar campos anidados a un record que ya existe.
- Tipo no relacionado, estrechar un tipo, `int`/`long` → float, cambiar la escala del decimal, quitar un símbolo de un enum.
- Esquemas cíclicos o condicionales. Avro `enum` se materializa como string; varios logical types (`uuid`, `duration`, `timestamp-micros`) no se conservan como tal. Ver el mapeo en la doc de schemas.
- JSON Schema no conserva el orden de declaración: Tableflow alfabetiza salvo `connect.index`. Un reorder no se aplica a la tabla; los campos nuevos van al final.

### Cómo evitar la suspensión

En los subjects que alimenta Tableflow (este repo no los administra; viven en el flujo de eda-core / Schema Registry):

- Compatibilidad `BACKWARD_TRANSITIVE`.
- Política `LOGICAL`. Rechaza el registro del esquema nuevo antes de que llegue a la tabla (`FIELD_DELETED`, `REQUIRED_FIELD_ADDED`, etc.). `LOGICAL` solo combina con `BACKWARD`, `BACKWARD_TRANSITIVE`, `FULL` o `FULL_TRANSITIVE`. Para Tableflow, Confluent pide `BACKWARD_TRANSITIVE`. `?force=true` salta el chequeo y puede suspender la tabla igual.

Para retirar o renombrar sin romper la tabla: dejar de producir el campo viejo, no borrarlo del esquema, y agregar el nombre nuevo como opcional al final.

## Otras restricciones de producto

- No existe en Confluent Platform. WarpStream Tableflow es otro producto (BYOC) y no es este stack.
- Flink en Confluent Cloud solo lee tablas Tableflow con **snapshot queries**. No hay streaming query sobre la tabla, ni lectura de Iceberg/Delta que no haya escrito Tableflow.
- `RecordNameStrategy` / `TopicRecordNameStrategy` (varios event types en un topic): Limited Availability, se configura en Flink.
- CSFLE: Limited Availability, con limitaciones propias en la doc de Confluent.
