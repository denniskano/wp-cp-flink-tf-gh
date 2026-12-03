#!/usr/bin/env bash
# Emite líneas vault-action para provider-secret de cada connection.
# Uso: collect-provider-vault-paths.sh <connections_dir> <environment_hv> [kv_mount]
# kv_mount: peve (desa) | cos (cert/prod). Default peve.
# Salida: {mount}/kv2/data/{env}/peve/ccloud/flink-connections/{provider-secret} secret | PROVIDER_KEY_{SAFE} ;
set -euo pipefail

DIR="${1:?connections_dir}"
ENV_HV="${2:?environment_hv}"
KV_MOUNT="${3:-peve}"
VARS_FILE="${DIR}/cc-flink-connections.yaml"

if [[ ! -f "${VARS_FILE}" ]]; then
  exit 0
fi

yq -r '.connections[] | [."connection-name", ."provider-secret"] | @tsv' "${VARS_FILE}" \
| while IFS=$'\t' read -r cname pref; do
  [[ -z "${cname}" || -z "${pref}" ]] && continue
  safe="$(echo "${cname}" | tr '-' '_' | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9_')"
  echo "${KV_MOUNT}/kv2/data/${ENV_HV}/peve/ccloud/flink-connections/${pref} secret | PROVIDER_KEY_${safe} ;"
done | sort -u
