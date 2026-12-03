#!/usr/bin/env bash
# Emite líneas vault-action para client_id/client_secret de unity|snowflake_open_catalog.
# Uso: collect-catalog-vault-paths.sh <cluster_tableflow_dir> <environment_hv> [kv_mount]
# Path: {mount}/kv2/data/{env}/peve/ccloud/tableflow/catalogs/{display-name}
set -euo pipefail

DIR="${1:?cluster_tableflow_dir}"
ENV_HV="${2:?environment_hv}"
KV_MOUNT="${3:-peve}"
CAT_FILE="${DIR}/cc-catalog.yaml"

if [[ ! -f "${CAT_FILE}" ]]; then
  exit 0
fi

n="$(yq -r '.catalog_integrations | length // 0' "${CAT_FILE}")"
i=0
while [[ "${i}" -lt "${n}" ]]; do
  ctype="$(yq -r ".catalog_integrations[$i].type // \"\"" "${CAT_FILE}")"
  dn="$(yq -r ".catalog_integrations[$i].\"display-name\" // \"\"" "${CAT_FILE}")"
  i=$((i + 1))
  [[ -n "${dn}" ]] || continue
  if [[ "${ctype}" != "unity" && "${ctype}" != "snowflake_open_catalog" ]]; then
    continue
  fi
  safe="$(echo "${dn}" | tr '-' '_' | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9_')"
  base="${KV_MOUNT}/kv2/data/${ENV_HV}/peve/ccloud/tableflow/catalogs/${dn}"
  echo "${base} client_id | CATALOG_CLIENT_ID_${safe} ;"
  echo "${base} client_secret | CATALOG_CLIENT_SECRET_${safe} ;"
done
