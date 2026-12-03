#!/usr/bin/env bash
# Plan/apply local contra un stack. Requiere Terraform y credenciales en env.
# Flink: corre codegen (gen_*_dinamic.sh) antes de terraform.
set -euo pipefail

STACK="${1:?stack (kafka-connect|…|flink-connections|tableflow-topics|tableflow-cluster|flink-statements|...)}"
ACTION="${2:-plan}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHDIR="${ROOT}/stacks/${STACK}"
EXTERNO="${EXTERNO:?set EXTERNO al clone del repo de resources}"
CODAPP="${CODAPP:-PEVE}"
ENV_FOLDER="${ENV_FOLDER:-desa}"
ENVIRONMENT_HV="${ENVIRONMENT_HV:-dev}"
export ENVIRONMENT_HV

if [[ ! -d "${CHDIR}" ]]; then
  echo "❌ no existe ${CHDIR}"
  exit 1
fi

# Codegen: templates al lado de cada stack (scripts/../templates)
cd "${ROOT}"

case "${STACK}" in
  kafka-connect)
    USE_CASE="${USE_CASE:?USE_CASE}"
    export TF_VAR_connectors_dir="${EXTERNO}/${CODAPP}/${ENV_FOLDER}/${USE_CASE}/connects"
    export TF_VAR_security_dir="${EXTERNO}/${CODAPP}/${ENV_FOLDER}/${USE_CASE}/security"
    ;;
  connect-plugins)
    export TF_VAR_smt_file="${EXTERNO}/${CODAPP}/${ENV_FOLDER}/smt.yaml"
    export TF_VAR_artifact_files="${TF_VAR_artifact_files:-{}}"
    ;;
  flink-compute-pool)
    ENVIRONMENT_ID="${ENVIRONMENT_ID:?ENVIRONMENT_ID (env-xxxxx)}"
    "${ROOT}/stacks/flink-compute-pool/scripts/gen_cp_flink_dinamic.sh" \
      "${ENVIRONMENT_ID}" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/compute-pool" \
      "${CHDIR}"
    ;;
  flink-connections)
    ORGANIZATION_ID="${ORGANIZATION_ID:?ORGANIZATION_ID}"
    ENVIRONMENT_ID="${ENVIRONMENT_ID:?ENVIRONMENT_ID}"
    : "${TF_VAR_flink_private_rest_endpoint:?TF_VAR_flink_private_rest_endpoint}"
    : "${TF_VAR_flink_api_key:?TF_VAR_flink_api_key}"
    : "${TF_VAR_flink_api_secret:?TF_VAR_flink_api_secret}"
    : "${TF_VAR_flink_principal_display_name:?TF_VAR_flink_principal_display_name}"
    : "${TF_VAR_connection_secrets:?TF_VAR_connection_secrets (JSON map)}"
    export TF_VAR_organization_id="${ORGANIZATION_ID}"
    export TF_VAR_environment_id="${ENVIRONMENT_ID}"
    "${ROOT}/stacks/flink-connections/scripts/validate-yaml.sh" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/connections"
    "${ROOT}/stacks/flink-connections/scripts/gen_conn_flink_dinamic.sh" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/connections" \
      "${CHDIR}"
    ;;
  tableflow-topics)
    : "${TF_VAR_tableflow_api_key:?TF_VAR_tableflow_api_key}"
    : "${TF_VAR_tableflow_api_secret:?TF_VAR_tableflow_api_secret}"
    ENVIRONMENT_ID="${ENVIRONMENT_ID:?ENVIRONMENT_ID}"
    KAFKA_CLUSTER_ID="${KAFKA_CLUSTER_ID:?KAFKA_CLUSTER_ID}"
    export TF_VAR_environment_id="${ENVIRONMENT_ID}"
    export TF_VAR_kafka_cluster_id="${KAFKA_CLUSTER_ID}"
    CHDIR="${ROOT}/stacks/tableflow"
    "${ROOT}/stacks/tableflow/scripts/validate-topics-yaml.sh" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/tableflow"
    "${ROOT}/stacks/tableflow/scripts/gen_tableflow_topics_dinamic.sh" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/tableflow" \
      "${CHDIR}"
    ;;
  tableflow-cluster)
    : "${TF_VAR_tableflow_api_key:?TF_VAR_tableflow_api_key}"
    : "${TF_VAR_tableflow_api_secret:?TF_VAR_tableflow_api_secret}"
    : "${TF_VAR_tableflow_sa_display_name:?TF_VAR_tableflow_sa_display_name}"
    : "${TF_VAR_schema_registry_id:?TF_VAR_schema_registry_id}"
    ENVIRONMENT_ID="${ENVIRONMENT_ID:?ENVIRONMENT_ID}"
    KAFKA_CLUSTER_ID="${KAFKA_CLUSTER_ID:?KAFKA_CLUSTER_ID}"
    CLUSTER_NAME="${CLUSTER_NAME:?CLUSTER_NAME (azure_eu2_kafka01)}"
    export TF_VAR_environment_id="${ENVIRONMENT_ID}"
    export TF_VAR_kafka_cluster_id="${KAFKA_CLUSTER_ID}"
    CHDIR="${ROOT}/stacks/tableflow"
    "${ROOT}/stacks/tableflow/scripts/validate-cluster-yaml.sh" \
      "${EXTERNO}/clusters/${CLUSTER_NAME}/${ENV_FOLDER}/tableflow"
    "${ROOT}/stacks/tableflow/scripts/gen_tableflow_cluster_dinamic.sh" \
      "${EXTERNO}/clusters/${CLUSTER_NAME}/${ENV_FOLDER}/tableflow" \
      "${CHDIR}"
    ;;
  flink-statements)
    PIPELINE="${PIPELINE:?PIPELINE}"
    ORGANIZATION_ID="${ORGANIZATION_ID:?ORGANIZATION_ID}"
    ENVIRONMENT_ID="${ENVIRONMENT_ID:?ENVIRONMENT_ID}"
    CATALOG_NAME="${CATALOG_NAME:-bcp_desa}"
    CLUSTER_NAME="${CLUSTER_NAME:-AZURE_EU2_DESA_KAFKA01}"
    CLUSTER_ID="${CLUSTER_ID:-lkc-xzyppq}"
    SCHEMA_REGISTRY_ID="${SCHEMA_REGISTRY_ID:-lsrc-9rgmm7}"
    ENVIRONMENT="${ENVIRONMENT:-DES}"
    FLINK_CREDS_B64="${FLINK_CREDS_B64:-$(printf '%s' '{}' | base64)}"
    if [[ -n "${FLINK_PRIVATE_REST_ENDPOINT:-}" ]]; then
      export TF_VAR_flink_private_rest_endpoint="${FLINK_PRIVATE_REST_ENDPOINT}"
    fi
    "${ROOT}/stacks/flink-statements/scripts/gen_rbac_flink_dinamic.sh" \
      "${ORGANIZATION_ID}" \
      "${ENVIRONMENT_ID}" \
      "${CLUSTER_ID}" \
      "${SCHEMA_REGISTRY_ID}" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/${PIPELINE}/security" \
      "${CHDIR}"
    "${ROOT}/stacks/flink-statements/scripts/gen_stmt_flink_dinamic.sh" \
      "${ORGANIZATION_ID}" \
      "${ENVIRONMENT_ID}" \
      "${CATALOG_NAME}" \
      "${CLUSTER_NAME}" \
      "${FLINK_CREDS_B64}" \
      "${EXTERNO}/${CODAPP}/${ENV_FOLDER}/${PIPELINE}/statement" \
      "${ENVIRONMENT}" \
      "${CHDIR}"
    ;;
  *)
    echo "❌ stack no cableado en tf.sh: ${STACK}"
    exit 1
    ;;
esac

cd "${CHDIR}"
terraform init -input=false
terraform "${ACTION}"
