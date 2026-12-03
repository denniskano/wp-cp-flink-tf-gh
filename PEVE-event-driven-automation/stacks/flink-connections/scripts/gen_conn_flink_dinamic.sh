#!/usr/bin/env bash
# Genera conn_flink.tf + data_cp_flink.tf + data_sa_flink.tf desde YAML.
# Uso: gen_conn_flink_dinamic.sh <connections_dir> <terraform_workdir>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/../templates"

RELATIVE_SUBPATH_SRC="${1:?connections_dir}"
RELATIVE_SUBPATH_TERRAFORM="${2:?terraform_workdir}"

VARS_FILE="cc-flink-connections.yaml"
YAML_FILE="${RELATIVE_SUBPATH_SRC}/${VARS_FILE}"

ARCHIVO_TPL_CONN="${TEMPLATES_DIR}/conn_flink.tf.tpl"
ARCHIVO_TPL_CP="${TEMPLATES_DIR}/data_cp_flink.tf.tpl"
ARCHIVO_TPL_SA="${TEMPLATES_DIR}/data_sa_flink.tf.tpl"

ARCHIVO_TF_CONN="conn_flink.tf"
ARCHIVO_TF_CP="data_cp_flink.tf"
ARCHIVO_TF_SA="data_sa_flink.tf"

if [[ ! -f "${YAML_FILE}" ]]; then
  echo "❌ Archivo no existe ${YAML_FILE}"
  exit 1
fi

rm -f "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CONN}" \
      "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CP}" \
      "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_SA}"

touch "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CONN}"
touch "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CP}"

# SA único (principal del workflow). Sin envsubst: el tpl solo usa var.* de Terraform.
cp "${ARCHIVO_TPL_SA}" "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_SA}"

# envsubst solo sustituye vars listadas (evita $ en endpoint).
ENVSUBST_VARS='$COMPUTE_POOL$CONNECTION_NAME$RESOURCE_NAME$CONNECTION_TYPE$ENDPOINT'

# Compute pools únicos
while IFS= read -r pool; do
  [[ -z "${pool}" || "${pool}" == "null" ]] && continue
  export COMPUTE_POOL="${pool}"
  cat <<EOF >> "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CP}"
$(envsubst "${ENVSUBST_VARS}" < "${ARCHIVO_TPL_CP}")
EOF
done < <(yq -r '.connections[]."compute-pool"' "${YAML_FILE}" | sort -u)

# Connections
while IFS=$'\t' read -r cname ctype endpoint pool; do
  [[ -z "${cname}" ]] && continue
  RESOURCE_NAME="$(echo "${cname}" | tr '-' '_' | tr '[:upper:]' '[:lower:]')"
  export CONNECTION_NAME="${cname}"
  export RESOURCE_NAME
  export CONNECTION_TYPE="${ctype}"
  export ENDPOINT="${endpoint}"
  export COMPUTE_POOL="${pool}"
  echo "CONN ${CONNECTION_NAME} type=${CONNECTION_TYPE} pool=${COMPUTE_POOL}"
  cat <<EOF >> "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CONN}"
$(envsubst "${ENVSUBST_VARS}" < "${ARCHIVO_TPL_CONN}")
EOF
done < <(yq -r '.connections[] | [."connection-name", .type, .endpoint, ."compute-pool"] | @tsv' "${YAML_FILE}")

echo "********** ${ARCHIVO_TF_CONN} *******"
cat "${RELATIVE_SUBPATH_TERRAFORM}/${ARCHIVO_TF_CONN}"
echo "FIN - LOAD FLINK CONNECTIONS"
