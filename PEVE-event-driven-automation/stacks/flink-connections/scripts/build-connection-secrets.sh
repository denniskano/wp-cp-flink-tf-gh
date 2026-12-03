#!/usr/bin/env bash
# Arma JSON TF_VAR_connection_secrets {"connection-name":"api_key",...}
# desde YAML + env PROVIDER_KEY_<SAFE> (SAFE = connection-name upper/underscore).
# Uso: build-connection-secrets.sh <connections_dir>
set -euo pipefail

DIR="${1:?connections_dir}"
VARS_FILE="${DIR}/cc-flink-connections.yaml"

if [[ ! -f "${VARS_FILE}" ]]; then
  echo "{}"
  exit 0
fi

parts=()
while IFS= read -r cname; do
  [[ -z "${cname}" ]] && continue
  safe="$(echo "${cname}" | tr '-' '_' | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9_')"
  var="PROVIDER_KEY_${safe}"
  val="${!var:-}"
  if [[ -z "${val}" ]]; then
    echo "❌ falta ${var} para connection-name=${cname}" >&2
    exit 1
  fi
  parts+=("$(jq -cn --arg k "${cname}" --arg v "${val}" '{($k): $v}')")
done < <(yq -r '.connections[] | ."connection-name"' "${VARS_FILE}")

if [[ "${#parts[@]}" -eq 0 ]]; then
  echo "{}"
  exit 0
fi

printf '%s\n' "${parts[@]}" | jq -cs 'add // {}'
