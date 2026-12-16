#!/usr/bin/env bash
# Genera tableflow_topics.tf + data_provider_integration.tf desde cc-tableflow.yaml
# Uso: gen_tableflow_topics_dinamic.sh <tableflow_dir> <terraform_workdir>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/../templates"
SRC="${1:?tableflow_dir}"
OUT="${2:?terraform_workdir}"
YAML="${SRC}/cc-tableflow.yaml"

safe() { echo "$1" | tr '-' '_' | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_'; }

pi_data_ref() {
  local cloud="$1" sname="$2"
  if [[ "${cloud}" == "aws" ]]; then
    echo "data.confluent_provider_integration.pi_${sname}"
  else
    echo "data.confluent_provider_integration_setup.pi_${sname}"
  fi
}

if [[ ! -f "${YAML}" ]]; then
  echo "❌ Archivo no existe ${YAML}"
  exit 1
fi

rm -f "${OUT}/tableflow_topics.tf" "${OUT}/data_provider_integration.tf" \
      "${OUT}/catalog_integrations.tf" "${OUT}/rbac_tableflow.tf" "${OUT}/data_sa_tableflow.tf" \
      "${OUT}/data_environment.tf"
touch "${OUT}/tableflow_topics.tf" "${OUT}/data_provider_integration.tf"

# Provider integrations únicos (display-name + cloud del primer topic que lo use)
declare -a SEEN_PI=()
n="$(yq -r '.tableflow_topics | length // 0' "${YAML}")"
i=0
while [[ "${i}" -lt "${n}" ]]; do
  pi="$(yq -r ".tableflow_topics[$i].storage.\"provider-integration\"" "${YAML}")"
  cloud="$(yq -r ".tableflow_topics[$i].storage.cloud // \"azure\"" "${YAML}")"
  i=$((i + 1))
  [[ -z "${pi}" || "${pi}" == "null" ]] && continue
  skip=0
  for s in "${SEEN_PI[@]+"${SEEN_PI[@]}"}"; do
    [[ "$s" == "${pi}" ]] && { skip=1; break; }
  done
  [[ "${skip}" -eq 1 ]] && continue
  SEEN_PI+=("${pi}")
  SAFE_NAME="$(safe "${pi}")"
  export DISPLAY_NAME="${pi}" SAFE_NAME
  if [[ "${cloud}" == "aws" ]]; then
    envsubst '$DISPLAY_NAME$SAFE_NAME' < "${TEMPLATES_DIR}/data_provider_integration_aws.tf.tpl" \
      >> "${OUT}/data_provider_integration.tf"
  else
    envsubst '$DISPLAY_NAME$SAFE_NAME' < "${TEMPLATES_DIR}/data_provider_integration_setup.tf.tpl" \
      >> "${OUT}/data_provider_integration.tf"
  fi
done

i=0
while [[ "${i}" -lt "${n}" ]]; do
  tname="$(yq -r ".tableflow_topics[$i].\"topic-name\"" "${YAML}")"
  cloud="$(yq -r ".tableflow_topics[$i].storage.cloud // \"azure\"" "${YAML}")"
  pi="$(yq -r ".tableflow_topics[$i].storage.\"provider-integration\"" "${YAML}")"
  TABLE_FORMATS_HCL="$(yq -r "[.tableflow_topics[$i].\"table-formats\"[] | \"\\\"\" + . + \"\\\"\"] | \"[\" + join(\", \") + \"]\"" "${YAML}")"
  SAFE_NAME="$(safe "${tname}")"
  PI_SAFE="$(safe "${pi}")"
  PI_DATA_REF="$(pi_data_ref "${cloud}" "${PI_SAFE}")"
  export TOPIC_NAME="${tname}" SAFE_NAME PI_SAFE PI_DATA_REF TABLE_FORMATS_HCL

  if [[ "${cloud}" == "aws" ]]; then
    export BUCKET_NAME
    BUCKET_NAME="$(yq -r ".tableflow_topics[$i].storage.bucket" "${YAML}")"
    envsubst '$TOPIC_NAME$SAFE_NAME$PI_SAFE$PI_DATA_REF$TABLE_FORMATS_HCL$BUCKET_NAME' \
      < "${TEMPLATES_DIR}/tableflow_topic_aws.tf.tpl" >> "${OUT}/tableflow_topics.tf"
  elif [[ "${cloud}" == "gcp" ]]; then
    export BUCKET_NAME
    BUCKET_NAME="$(yq -r ".tableflow_topics[$i].storage.bucket" "${YAML}")"
    envsubst '$TOPIC_NAME$SAFE_NAME$PI_SAFE$PI_DATA_REF$TABLE_FORMATS_HCL$BUCKET_NAME' \
      < "${TEMPLATES_DIR}/tableflow_topic_gcp.tf.tpl" >> "${OUT}/tableflow_topics.tf"
  else
    export STORAGE_ACCOUNT CONTAINER_NAME
    STORAGE_ACCOUNT="$(yq -r ".tableflow_topics[$i].storage.\"storage-account\"" "${YAML}")"
    CONTAINER_NAME="$(yq -r ".tableflow_topics[$i].storage.container" "${YAML}")"
    envsubst '$TOPIC_NAME$SAFE_NAME$PI_SAFE$PI_DATA_REF$TABLE_FORMATS_HCL$STORAGE_ACCOUNT$CONTAINER_NAME' \
      < "${TEMPLATES_DIR}/tableflow_topic_azure.tf.tpl" >> "${OUT}/tableflow_topics.tf"
  fi
  echo "TOPIC ${tname} cloud=${cloud} pi=${pi}"
  i=$((i + 1))
done

echo "FIN - LOAD TABLEFLOW TOPICS n=${n}"
