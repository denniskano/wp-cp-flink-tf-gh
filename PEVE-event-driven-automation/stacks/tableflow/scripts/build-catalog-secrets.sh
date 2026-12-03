#!/usr/bin/env bash
# Arma JSON TF_VAR_catalog_secrets {"display-name":{"client_id":"...","client_secret":"..."}}
# desde YAML + env CATALOG_CLIENT_{ID,SECRET}_<SAFE>.
# Uso: build-catalog-secrets.sh <cluster_tableflow_dir>
set -euo pipefail

DIR="${1:?cluster_tableflow_dir}"
CAT_FILE="${DIR}/cc-catalog.yaml"

if [[ ! -f "${CAT_FILE}" ]]; then
  echo "{}"
  exit 0
fi

parts=()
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
  id_var="CATALOG_CLIENT_ID_${safe}"
  sec_var="CATALOG_CLIENT_SECRET_${safe}"
  id_val="${!id_var:-}"
  sec_val="${!sec_var:-}"
  if [[ -z "${id_val}" || -z "${sec_val}" ]]; then
    echo "❌ faltan ${id_var}/${sec_var} para catalog display-name=${dn}" >&2
    exit 1
  fi
  parts+=("$(jq -cn --arg k "${dn}" --arg id "${id_val}" --arg sec "${sec_val}" \
    '{($k): {client_id: $id, client_secret: $sec}}')")
done

if [[ "${#parts[@]}" -eq 0 ]]; then
  echo "{}"
  exit 0
fi

printf '%s\n' "${parts[@]}" | jq -cs 'add // {}'
