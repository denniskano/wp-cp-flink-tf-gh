#!/usr/bin/env bash
# Valida cc-flink-connections.yaml (único archivo esperado) y campos mínimos.
# Uso: validate-yaml.sh <connections_dir>
# Compatible bash 3.2+ (sin declare -A).
set -euo pipefail

DIR="${1:?connections_dir}"

# Solo types con api_key en el codegen actual (no BEDROCK/VERTEXAI/MONGODB/…).
ALLOWED_TYPES='^(OPENAI|AZUREML|AZUREOPENAI|GOOGLEAI|ELASTIC|PINECONE)$'
VARS_FILE="${DIR}/cc-flink-connections.yaml"

safe_key() {
  echo "$1" | tr '-' '_' | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9_'
}

list_has() {
  local needle="$1"
  local list="$2"
  local line
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    if [[ "${line}" == "${needle}" ]]; then
      return 0
    fi
  done <<< "${list}"
  return 1
}

if [[ ! -d "${DIR}" ]]; then
  echo "❌ no existe ${DIR}"
  exit 1
fi

if [[ ! -f "${VARS_FILE}" ]]; then
  echo "❌ falta ${VARS_FILE} (nombre fijo requerido)"
  exit 1
fi

extra=0
while IFS= read -r -d '' yf; do
  base="$(basename "${yf}")"
  if [[ "${base}" != "cc-flink-connections.yaml" ]]; then
    echo "❌ YAML no soportado: ${yf} (solo cc-flink-connections.yaml)"
    extra=$((extra + 1))
  fi
done < <(find "${DIR}" -maxdepth 1 -type f -name '*.yaml' -print0)
if [[ "${extra}" -gt 0 ]]; then
  exit 1
fi

n="$(yq -r '.connections | length // 0' "${VARS_FILE}")"
# connections: [] es válido: plan-apply elimina del state las connections que ya no están.
if [[ "${n}" -eq 0 ]]; then
  echo "OK connections file=${VARS_FILE} n=0 (baja total vía apply)"
  exit 0
fi

errors=0
seen_names=""
seen_safes=""
safe_owners=""

i=0
while [[ "${i}" -lt "${n}" ]]; do
  cname="$(yq -r ".connections[$i].\"connection-name\" // \"\"" "${VARS_FILE}")"
  ctype="$(yq -r ".connections[$i].type // \"\"" "${VARS_FILE}")"
  endpoint="$(yq -r ".connections[$i].endpoint // \"\"" "${VARS_FILE}")"
  pool="$(yq -r ".connections[$i].\"compute-pool\" // \"\"" "${VARS_FILE}")"
  pref="$(yq -r ".connections[$i].\"provider-secret\" // \"\"" "${VARS_FILE}")"

  if [[ -z "${cname}" ]]; then
    echo "❌ [$i]: connection-name vacío"
    errors=$((errors + 1))
    i=$((i + 1))
    continue
  fi
  [[ -n "${endpoint}" ]] || { echo "❌ [$i]: endpoint vacío"; errors=$((errors + 1)); }
  [[ -n "${pool}" ]] || { echo "❌ [$i]: compute-pool vacío"; errors=$((errors + 1)); }
  [[ -n "${pref}" ]] || { echo "❌ [$i]: provider-secret vacío"; errors=$((errors + 1)); }
  [[ -n "${ctype}" ]] || { echo "❌ [$i]: type vacío"; errors=$((errors + 1)); }

  if [[ -n "${ctype}" && ! "${ctype}" =~ ${ALLOWED_TYPES} ]]; then
    echo "❌ [$i]: type=${ctype} no soportado por este stack (api_key). Use OPENAI|AZUREML|AZUREOPENAI|GOOGLEAI|ELASTIC|PINECONE"
    errors=$((errors + 1))
  fi

  if list_has "${cname}" "${seen_names}"; then
    echo "❌ connection-name duplicado: ${cname}"
    errors=$((errors + 1))
  else
    seen_names="${seen_names}${cname}"$'\n'
  fi

  sk="$(safe_key "${cname}")"
  if list_has "${sk}" "${seen_safes}"; then
    owner=""
    while IFS= read -r pair; do
      [[ -z "${pair}" ]] && continue
      key="${pair%%=*}"
      val="${pair#*=}"
      if [[ "${key}" == "${sk}" ]]; then
        owner="${val}"
        break
      fi
    done <<< "${safe_owners}"
    echo "❌ PROVIDER_KEY_${sk} colisiona (connection-name sanitizado). Renombre '${cname}' vs '${owner}'"
    errors=$((errors + 1))
  else
    seen_safes="${seen_safes}${sk}"$'\n'
    safe_owners="${safe_owners}${sk}=${cname}"$'\n'
  fi

  i=$((i + 1))
done

if [[ "${errors}" -gt 0 ]]; then
  echo "❌ validate-yaml connections: ${errors} error(es)"
  exit 1
fi
echo "OK connections file=${VARS_FILE} n=${n}"
