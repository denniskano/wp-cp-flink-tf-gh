# Deploy y ciclo de vida

Solo action **`plan-apply`**. No hay `destroy`.

Checklist rápida (primera vez): [checklist-codapp.md](checklist-codapp.md).

## Requisitos del workflow

| Requisito | Detalle |
|---|---|
| Rama del workflow | Disparar desde **`automation-v3-flink-stream-processing`** (`BRANCH_AUTOMATION`). Otra rama → el job PREPARE falla. |
| YAML que aplica | Siempre el de **`master`** de este repo (`RESOURCES_BRANCH_EXTERNO`). El PR debe estar **mergeado** antes del run. |
| IAC | Default `master` de `PEVE-event-driven-automation`. Override con input **`iac_ref`** (branch/tag/SHA) mientras el stack no esté mergeado. |
| Action | Única opción útil: **`plan-apply`**. El input existe por convención; el pipeline siempre hace plan (CI) + apply (CD). No hay plan-only ni destroy. |

## Cómo desplegar

1. Merge a `master` en este repo: YAML bajo `{CODAPP}/{env}/connections/`.  
2. Confirmar secret(s) en [Vault](vault.md).  
3. En **PEVE-event-driven-resources-v2**, desde `automation-v3-flink-stream-processing`:  
   `Deploy Flink Connections-{Desa|Cert|Prod}-2.0`  
   - `CODAPP` = 4 letras (o `XXXX-PARTNER`)  
   - `action` = `plan-apply`  
   - `iac_ref` = opcional (default `master`)

### CI vs CD

| Job | Qué hace |
|---|---|
| **CI** (`ci-flink-connections`) | Validate → Vault → codegen → `terraform plan` |
| **CD** (`cd-flink-connections`) | Misma preparación → `terraform apply -auto-approve` (environment de aprobación GitHub) |

Ambos corren en cadena tras PREPARE. “Plan-apply” = ver el plan en CI y el apply en CD, no un toggle del input.

## Alta / cambio / baja

| Objetivo | Qué editar | Efecto |
|---|---|---|
| **Alta** | Agregar ítem + Vault | Crea la connection en Confluent |
| **Cambio** (endpoint, type, pool, …) | Editar ítem | Update o recreate (ForceNew según provider) |
| **Baja** | Quitar el ítem | Terraform elimina esa connection |
| **Baja total** | `connections: []` (archivo se mantiene) | Elimina todas del state |
| Renombrar `connection-name` | Baja + alta (cambia address) | Recrea; actualiza el SQL que la referencia |

No borres la carpeta ni el archivo para “limpiar”: sin `cc-flink-connections.yaml` el job falla. Vacío = `connections: []`.

## State (referencia)

Container `tf-flink-conn-{dev\|cert\|prod}`.  
Key: `{env_state}/{CODAPP}/ccloud-flink/connections/tf-flink-conn.tfstate`  
donde carpeta YAML `desa` → state/Vault `dev` (ver [vault.md](vault.md)).

Ejemplos: [ejemplos.md](ejemplos.md).
