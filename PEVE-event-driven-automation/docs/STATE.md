# State

Backend Azure RM. El workflow manda `storage_account_name`, `container_name` y `key` en el `init`.

| Stack | Container | Key |
|---|---|---|
| kafka-connect | tf-connect-dev / -cert / -prod | `{env}/{CODAPP}/{use_case}/tf-connect.tfstate` |
| connect-plugins | tf-connect-dev | `dev/{CODAPP}/connect-plugins/tf-connect-plugins.tfstate` |
| flink-compute-pool | tf-flink-cps-dev | `dev/{CODAPP}/ccloud-flink/compute-pool/tf-flink-cps.tfstate` |
| flink-connections | tf-flink-conn-dev / -cert / -prod | `{env}/{CODAPP}/ccloud-flink/connections/tf-flink-conn.tfstate` |
| tableflow (topics) | tf-tableflow-dev / -cert / -prod | `{env}/{CODAPP}/{cluster}/ccloud-tableflow/tf-tableflow.tfstate` |
| tableflow (cluster) | tf-tableflow-dev / -cert / -prod | `{env}/clusters/{cluster}/tableflow/tf-tableflow-cluster.tfstate` |
| flink-statements | tf-flink-stm-dev / -cert / -prod | `{env}/{CODAPP}/ccloud-flink/{pipeline}/tf-flink-rbacs.tfstate` (RBAC) y `…/tf-flink-stmts.tfstate` (DDL+DML) |
| eda-core | tf-peve-resources | `{DESA}/{CODAPP}/{cc\|cfk}/tf-{properties_name}.tfstate` (topics). RBAC y SR agregan `-rbac` / `-schemaregistry`. Lo arma `stacks/eda-core/scripts/terraform_task.sh`. |

### Mapeo carpeta YAML → `{env}` en la key (Flink)

| Carpeta en resources (`…/{carpeta}/connections` o pipeline) | Prefijo `{env}` en blob |
|---|---|
| `desa` | `dev` |
| `cert` | `cert` |
| `prod` | `prod` |

Ejemplo connections DESA: `dev/PEVE/ccloud-flink/connections/tf-flink-conn.tfstate`.

Si más adelante se llenan los otros stacks, key **nueva**. No reutilizar `tf-connect.tfstate`, `tf-connect-plugins.tfstate` ni las de Flink.

El blob viejo `tf-flink-rbacs-stmts.tfstate` ya no se usa: se partió en rbac + stmts.
