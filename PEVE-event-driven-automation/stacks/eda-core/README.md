# eda-core

Topics, Schema Registry, RBAC y data sources de SA. El HCL no está escrito a mano: lo arman `scripts/generate_*_dinamic.sh` a partir de `templates/`.

En el runner el HCL generado va a `./automation` (`terraform_task.sh`, `-chdir=./automation`). El YAML sale de `PEVE-event-driven-resources-v3`.

Provider: Terraform `~> 1.12.2`, Confluent `~> 2.85.0`. El state vive en `tf-peve-resources`; la key la arma `terraform_task.sh` (ver [docs/STATE.md](../../docs/STATE.md)).
