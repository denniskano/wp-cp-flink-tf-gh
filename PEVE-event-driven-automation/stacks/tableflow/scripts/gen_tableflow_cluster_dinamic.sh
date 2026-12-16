#!/usr/bin/env bash
# Genera catalog + data provider + RBAC SA desde clusters/.../tableflow (+ security sibling).
# Uso: gen_tableflow_cluster_dinamic.sh <cluster_tableflow_dir> <terraform_workdir>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/../templates"
SRC="${1:?cluster_tableflow_dir}"
OUT="${2:?terraform_workdir}"
PI_YAML="${SRC}/cc-provider-integration.yaml"
CAT_YAML="${SRC}/cc-catalog.yaml"
SEC_DIR="$(cd "${SRC}/.." && pwd)/security"
SEC_YAML=""
if [[ -d "${SEC_DIR}" ]]; then
  SEC_YAML="$(find "${SEC_DIR}" -maxdepth 1 -type f -name 'cc-tableflow-rbac-*.yaml' | head -1 || true)"
fi

safe() { echo "$1" | tr '-' '_' | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_'; }

# AWS v1 PI → data.confluent_provider_integration; Azure/GCP setup → *_setup
pi_data_ref() {
  local cloud="$1" sname="$2"
  if [[ "${cloud}" == "aws" ]]; then
    echo "data.confluent_provider_integration.pi_${sname}"
  else
    echo "data.confluent_provider_integration_setup.pi_${sname}"
  fi
}

emit_pi_data() {
  local dn="$1" cloud="$2" sname
  sname="$(safe "${dn}")"
  export DISPLAY_NAME="${dn}" SAFE_NAME="${sname}"
  if [[ "${cloud}" == "aws" ]]; then
    envsubst '$DISPLAY_NAME$SAFE_NAME' < "${TEMPLATES_DIR}/data_provider_integration_aws.tf.tpl" \
      >> "${OUT}/data_provider_integration.tf"
  else
    envsubst '$DISPLAY_NAME$SAFE_NAME' < "${TEMPLATES_DIR}/data_provider_integration_setup.tf.tpl" \
      >> "${OUT}/data_provider_integration.tf"
  fi
}

rm -f "${OUT}/tableflow_topics.tf" "${OUT}/data_provider_integration.tf" \
      "${OUT}/catalog_integrations.tf" "${OUT}/rbac_tableflow.tf" "${OUT}/data_sa_tableflow.tf" \
      "${OUT}/data_environment.tf"
touch "${OUT}/data_provider_integration.tf" "${OUT}/catalog_integrations.tf" "${OUT}/rbac_tableflow.tf"

cp "${TEMPLATES_DIR}/data_environment.tf.tpl" "${OUT}/data_environment.tf"
cp "${TEMPLATES_DIR}/data_sa_tableflow.tf.tpl" "${OUT}/data_sa_tableflow.tf"
cp "${TEMPLATES_DIR}/rbac_cloud_cluster_admin.tf.tpl" "${OUT}/rbac_tableflow.tf"

# Providers + Assigner
n_pi="$(yq -r '.provider_integrations | length // 0' "${PI_YAML}")"
i=0
while [[ "${i}" -lt "${n_pi}" ]]; do
  dn="$(yq -r ".provider_integrations[$i].\"display-name\"" "${PI_YAML}")"
  cloud="$(yq -r ".provider_integrations[$i].cloud // \"azure\"" "${PI_YAML}")"
  [[ -z "${dn}" || "${dn}" == "null" ]] && { i=$((i + 1)); continue; }
  SAFE_NAME="$(safe "${dn}")"
  emit_pi_data "${dn}" "${cloud}"
  export SAFE_NAME PI_DATA_REF
  PI_DATA_REF="$(pi_data_ref "${cloud}" "${SAFE_NAME}")"
  envsubst '$SAFE_NAME$PI_DATA_REF' < "${TEMPLATES_DIR}/rbac_assigner_pi.tf.tpl" \
    >> "${OUT}/rbac_tableflow.tf"
  i=$((i + 1))
done

# Catalogs
n="$(yq -r '.catalog_integrations | length // 0' "${CAT_YAML}")"
i=0
while [[ "${i}" -lt "${n}" ]]; do
  dn="$(yq -r ".catalog_integrations[$i].\"display-name\"" "${CAT_YAML}")"
  ctype="$(yq -r ".catalog_integrations[$i].type" "${CAT_YAML}")"
  SAFE_NAME="$(safe "${dn}")"
  export DISPLAY_NAME="${dn}" SAFE_NAME
  case "${ctype}" in
    aws_glue)
      pi="$(yq -r ".catalog_integrations[$i].\"provider-integration\"" "${CAT_YAML}")"
      PI_SAFE="$(safe "${pi}")"
      # cloud del PI en YAML cluster
      pi_cloud="$(yq -r ".provider_integrations[] | select(.\"display-name\" == \"${pi}\") | .cloud // \"aws\"" "${PI_YAML}" | head -1)"
      [[ -z "${pi_cloud}" || "${pi_cloud}" == "null" ]] && pi_cloud="aws"
      if ! grep -q "\"pi_${PI_SAFE}\"" "${OUT}/data_provider_integration.tf" 2>/dev/null; then
        emit_pi_data "${pi}" "${pi_cloud}"
        SAFE_NAME="${PI_SAFE}" PI_DATA_REF="$(pi_data_ref "${pi_cloud}" "${PI_SAFE}")" \
          envsubst '$SAFE_NAME$PI_DATA_REF' < "${TEMPLATES_DIR}/rbac_assigner_pi.tf.tpl" \
          >> "${OUT}/rbac_tableflow.tf"
      fi
      export PI_SAFE PI_DATA_REF
      PI_DATA_REF="$(pi_data_ref "${pi_cloud}" "${PI_SAFE}")"
      DISPLAY_NAME="${dn}" SAFE_NAME="$(safe "${dn}")" \
        envsubst '$DISPLAY_NAME$SAFE_NAME$PI_SAFE$PI_DATA_REF' < "${TEMPLATES_DIR}/catalog_aws_glue.tf.tpl" \
        >> "${OUT}/catalog_integrations.tf"
      ;;
    unity)
      export WORKSPACE_ENDPOINT CATALOG_NAME
      WORKSPACE_ENDPOINT="$(yq -r ".catalog_integrations[$i].\"workspace-endpoint\"" "${CAT_YAML}")"
      CATALOG_NAME="$(yq -r ".catalog_integrations[$i].\"catalog-name\"" "${CAT_YAML}")"
      envsubst '$DISPLAY_NAME$SAFE_NAME$WORKSPACE_ENDPOINT$CATALOG_NAME' \
        < "${TEMPLATES_DIR}/catalog_unity.tf.tpl" >> "${OUT}/catalog_integrations.tf"
      ;;
    biglake)
      pi="$(yq -r ".catalog_integrations[$i].\"provider-integration\"" "${CAT_YAML}")"
      PI_SAFE="$(safe "${pi}")"
      pi_cloud="$(yq -r ".provider_integrations[] | select(.\"display-name\" == \"${pi}\") | .cloud // \"gcp\"" "${PI_YAML}" | head -1)"
      [[ -z "${pi_cloud}" || "${pi_cloud}" == "null" ]] && pi_cloud="gcp"
      if ! grep -q "\"pi_${PI_SAFE}\"" "${OUT}/data_provider_integration.tf" 2>/dev/null; then
        emit_pi_data "${pi}" "${pi_cloud}"
        SAFE_NAME="${PI_SAFE}" PI_DATA_REF="$(pi_data_ref "${pi_cloud}" "${PI_SAFE}")" \
          envsubst '$SAFE_NAME$PI_DATA_REF' < "${TEMPLATES_DIR}/rbac_assigner_pi.tf.tpl" \
          >> "${OUT}/rbac_tableflow.tf"
      fi
      export PI_SAFE PI_DATA_REF GCP_PROJECT_ID CATALOG_NAME CUSTOM_NAMESPACE_LINE
      PI_DATA_REF="$(pi_data_ref "${pi_cloud}" "${PI_SAFE}")"
      GCP_PROJECT_ID="$(yq -r ".catalog_integrations[$i].\"gcp-project-id\"" "${CAT_YAML}")"
      CATALOG_NAME="$(yq -r ".catalog_integrations[$i].\"catalog-name\"" "${CAT_YAML}")"
      ns="$(yq -r ".catalog_integrations[$i].\"custom-namespace\" // \"\"" "${CAT_YAML}")"
      CUSTOM_NAMESPACE_LINE=""
      if [[ -n "${ns}" && "${ns}" != "null" ]]; then
        CUSTOM_NAMESPACE_LINE="    custom_namespace        = \"${ns}\""
      fi
      DISPLAY_NAME="${dn}" SAFE_NAME="$(safe "${dn}")" \
        envsubst '$DISPLAY_NAME$SAFE_NAME$PI_SAFE$PI_DATA_REF$GCP_PROJECT_ID$CATALOG_NAME$CUSTOM_NAMESPACE_LINE' \
        < "${TEMPLATES_DIR}/catalog_biglake.tf.tpl" >> "${OUT}/catalog_integrations.tf"
      ;;
    snowflake_open_catalog)
      export ENDPOINT WAREHOUSE ALLOWED_SCOPE
      ENDPOINT="$(yq -r ".catalog_integrations[$i].endpoint" "${CAT_YAML}")"
      WAREHOUSE="$(yq -r ".catalog_integrations[$i].warehouse" "${CAT_YAML}")"
      ALLOWED_SCOPE="$(yq -r ".catalog_integrations[$i].\"allowed-scope\"" "${CAT_YAML}")"
      envsubst '$DISPLAY_NAME$SAFE_NAME$ENDPOINT$WAREHOUSE$ALLOWED_SCOPE' \
        < "${TEMPLATES_DIR}/catalog_snowflake.tf.tpl" >> "${OUT}/catalog_integrations.tf"
      ;;
    *)
      echo "❌ type no soportado en codegen: ${ctype}"; exit 1
      ;;
  esac
  echo "CATALOG ${dn} type=${ctype}"
  i=$((i + 1))
done

if [[ -n "${SEC_YAML}" ]]; then
  echo "RBAC security file: ${SEC_YAML}"
fi
cat "${TEMPLATES_DIR}/rbac_developer_read_sr.tf.tpl" >> "${OUT}/rbac_tableflow.tf"

echo "FIN - LOAD TABLEFLOW CLUSTER"
