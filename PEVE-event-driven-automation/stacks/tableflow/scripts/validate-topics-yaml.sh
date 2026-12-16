#!/usr/bin/env bash
# Valida cc-tableflow.yaml (CODAPP). Solo BYOS.
# Uso: validate-topics-yaml.sh <tableflow_dir>
set -euo pipefail

DIR="${1:?tableflow_dir}"
VARS_FILE="${DIR}/cc-tableflow.yaml"
ALLOWED_FMT='^(ICEBERG|DELTA)$'
ALLOWED_CLOUD='^(azure|aws|gcp)$'
GCS_BUCKET_RE='^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$'
NAME_RE='^[A-Za-z0-9][A-Za-z0-9._-]*$'
TOPIC_RE='^[A-Za-z0-9][A-Za-z0-9._-]*$'
AZ_SA_RE='^[a-z0-9]{3,24}$'
AZ_CONT_RE='^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$'
AWS_BUCKET_RE='^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$'

safe() { echo "$1" | tr '-' '_' | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_'; }

# rechaza metacaracteres que romperían HCL vía envsubst
hcl_safe() {
  local v="$1" label="$2"
  if [[ "${v}" == *$'\n'* || "${v}" == *$'\r'* ]]; then
    echo "❌ ${label}: contiene newline"; return 1
  fi
  if [[ "${v}" == *'$'* || "${v}" == *'"'* || "${v}" == *'\\'* || "${v}" == *'%{'* ]]; then
    echo "❌ ${label}: caracteres no permitidos (\$, \", \\, %{)"
    return 1
  fi
  return 0
}

if [[ ! -d "${DIR}" ]]; then
  echo "❌ no existe ${DIR}"
  exit 1
fi
if [[ ! -f "${VARS_FILE}" ]]; then
  echo "❌ falta ${VARS_FILE}"
  exit 1
fi

extra=0
while IFS= read -r -d '' yf; do
  base="$(basename "${yf}")"
  if [[ "${base}" != "cc-tableflow.yaml" ]]; then
    echo "❌ YAML no soportado: ${yf} (solo cc-tableflow.yaml)"
    extra=$((extra + 1))
  fi
done < <(find "${DIR}" -maxdepth 1 -type f -name '*.yaml' -print0)
[[ "${extra}" -eq 0 ]] || exit 1

n="$(yq -r '.tableflow_topics | length // 0' "${VARS_FILE}")"
if [[ "${n}" -eq 0 ]]; then
  echo "OK tableflow topics n=0 (baja total vía apply) file=${VARS_FILE}"
  exit 0
fi

errors=0
seen=""
seen_safe=""
seen_pi=""
seen_pi_safe=""
i=0
while [[ "${i}" -lt "${n}" ]]; do
  tname="$(yq -r ".tableflow_topics[$i].\"topic-name\" // \"\"" "${VARS_FILE}")"
  mode="$(yq -r ".tableflow_topics[$i].storage.mode // \"\"" "${VARS_FILE}")"
  cloud="$(yq -r ".tableflow_topics[$i].storage.cloud // \"azure\"" "${VARS_FILE}")"
  pi="$(yq -r ".tableflow_topics[$i].storage.\"provider-integration\" // \"\"" "${VARS_FILE}")"
  fmts="$(yq -r ".tableflow_topics[$i].\"table-formats\" // [] | .[]" "${VARS_FILE}")"

  if [[ -z "${tname}" ]]; then
    echo "❌ [$i]: topic-name vacío"; errors=$((errors + 1)); i=$((i + 1)); continue
  fi
  if [[ ! "${tname}" =~ ${TOPIC_RE} ]]; then
    echo "❌ [$i]: topic-name='${tname}' charset inválido (${TOPIC_RE})"; errors=$((errors + 1))
  fi
  hcl_safe "${tname}" "[$i] topic-name" || errors=$((errors + 1))
  if echo "${seen}" | grep -qxF "${tname}"; then
    echo "❌ topic-name duplicado: ${tname}"; errors=$((errors + 1))
  else
    seen="${seen}${tname}"$'\n'
  fi
  s="$(safe "${tname}")"
  if [[ -z "${s}" ]]; then
    echo "❌ [$i]: topic-name='${tname}' no produce resource name válido"; errors=$((errors + 1))
  elif echo "${seen_safe}" | grep -qxF "${s}"; then
    echo "❌ topic safe() colisión: '${tname}' → ${s}"
    errors=$((errors + 1))
  else
    seen_safe="${seen_safe}${s}"$'\n'
  fi
  if [[ "${mode}" != "byos" ]]; then
    echo "❌ [$i]: storage.mode=${mode:-∅} — solo byos"; errors=$((errors + 1))
  fi
  if [[ ! "${cloud}" =~ ${ALLOWED_CLOUD} ]]; then
    echo "❌ [$i]: storage.cloud=${cloud} (azure|aws|gcp)"; errors=$((errors + 1))
  fi
  if [[ -z "${pi}" ]]; then
    echo "❌ [$i]: provider-integration vacío"; errors=$((errors + 1))
  elif [[ ! "${pi}" =~ ${NAME_RE} ]]; then
    echo "❌ [$i]: provider-integration='${pi}' charset inválido (${NAME_RE})"
    errors=$((errors + 1))
  else
    hcl_safe "${pi}" "[$i] provider-integration" || errors=$((errors + 1))
    if ! echo "${seen_pi}" | grep -qxF "${pi}"; then
      seen_pi="${seen_pi}${pi}"$'\n'
      ps="$(safe "${pi}")"
      if echo "${seen_pi_safe}" | grep -qxF "${ps}"; then
        echo "❌ provider-integration safe() colisión: '${pi}' → ${ps}"
        errors=$((errors + 1))
      else
        seen_pi_safe="${seen_pi_safe}${ps}"$'\n'
      fi
    fi
  fi

  if [[ "${cloud}" == "azure" ]]; then
    sa="$(yq -r ".tableflow_topics[$i].storage.\"storage-account\" // \"\"" "${VARS_FILE}")"
    cn="$(yq -r ".tableflow_topics[$i].storage.container // \"\"" "${VARS_FILE}")"
    if [[ -z "${sa}" ]]; then
      echo "❌ [$i]: storage-account vacío"; errors=$((errors + 1))
    elif [[ ! "${sa}" =~ ${AZ_SA_RE} ]]; then
      echo "❌ [$i]: storage-account='${sa}' inválido (${AZ_SA_RE})"; errors=$((errors + 1))
    else
      hcl_safe "${sa}" "[$i] storage-account" || errors=$((errors + 1))
    fi
    if [[ -z "${cn}" ]]; then
      echo "❌ [$i]: container vacío"; errors=$((errors + 1))
    elif [[ ! "${cn}" =~ ${AZ_CONT_RE} ]]; then
      echo "❌ [$i]: container='${cn}' inválido (${AZ_CONT_RE})"; errors=$((errors + 1))
    else
      hcl_safe "${cn}" "[$i] container" || errors=$((errors + 1))
    fi
  elif [[ "${cloud}" == "aws" || "${cloud}" == "gcp" ]]; then
    bn="$(yq -r ".tableflow_topics[$i].storage.bucket // \"\"" "${VARS_FILE}")"
    bucket_re="${AWS_BUCKET_RE}"
    [[ "${cloud}" == "gcp" ]] && bucket_re="${GCS_BUCKET_RE}"
    if [[ -z "${bn}" ]]; then
      echo "❌ [$i]: bucket vacío"; errors=$((errors + 1))
    elif [[ ! "${bn}" =~ ${bucket_re} ]]; then
      echo "❌ [$i]: bucket='${bn}' inválido (${bucket_re})"; errors=$((errors + 1))
    else
      hcl_safe "${bn}" "[$i] bucket" || errors=$((errors + 1))
    fi
  fi

  if [[ -z "${fmts}" ]]; then
    echo "❌ [$i]: table-formats vacío"; errors=$((errors + 1))
  else
    while IFS= read -r f; do
      [[ -z "${f}" ]] && continue
      if [[ ! "${f}" =~ ${ALLOWED_FMT} ]]; then
        echo "❌ [$i]: table-format=${f} (ICEBERG|DELTA)"; errors=$((errors + 1))
      fi
    done <<< "${fmts}"
  fi
  i=$((i + 1))
done

[[ "${errors}" -eq 0 ]] || { echo "❌ validate topics: ${errors} error(es)"; exit 1; }
echo "OK tableflow topics file=${VARS_FILE} n=${n}"
