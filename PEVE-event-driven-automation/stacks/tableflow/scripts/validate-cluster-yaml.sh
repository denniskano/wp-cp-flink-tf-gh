#!/usr/bin/env bash
# Valida YAML cluster: cc-provider-integration.yaml + cc-catalog.yaml + security RBAC.
# Uso: validate-cluster-yaml.sh <cluster_tableflow_dir>
#   dir = …/clusters/{cluster}/{env}/tableflow
set -euo pipefail

DIR="${1:?cluster_tableflow_dir}"
PI_FILE="${DIR}/cc-provider-integration.yaml"
CAT_FILE="${DIR}/cc-catalog.yaml"
SEC_DIR="$(cd "${DIR}/.." && pwd)/security"
ALLOWED_CAT='^(aws_glue|unity|snowflake_open_catalog|biglake)$'
GCP_PROJECT_RE='^[a-z][a-z0-9-]{4,28}[a-z0-9]$'
# display-name → Vault path + TF resource; sin espacios ni /
NAME_RE='^[A-Za-z0-9][A-Za-z0-9._-]*$'
HTTPS_RE='^https://[A-Za-z0-9._/-]+$'
SCOPE_RE='^[A-Za-z0-9:_./-]+$'

safe() { echo "$1" | tr '-' '_' | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_'; }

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
if [[ ! -f "${PI_FILE}" ]]; then
  echo "❌ falta ${PI_FILE}"
  exit 1
fi
if [[ ! -f "${CAT_FILE}" ]]; then
  echo "❌ falta ${CAT_FILE}"
  exit 1
fi

errors=0
SA_RE='^SA_[A-Z0-9_]+$'
REQUIRED_ROLES=$'Assigner\nCloudClusterAdmin\nDeveloperRead'
SEC_YAML=""
sec_count=0
if [[ -d "${SEC_DIR}" ]]; then
  while IFS= read -r -d '' f; do
    sec_count=$((sec_count + 1))
    SEC_YAML="${f}"
  done < <(find "${SEC_DIR}" -maxdepth 1 -type f -name 'cc-tableflow-rbac-*.yaml' -print0 | sort -z)
fi
if [[ "${sec_count}" -eq 0 ]]; then
  echo "❌ falta ${SEC_DIR}/cc-tableflow-rbac-*.yaml"
  errors=$((errors + 1))
elif [[ "${sec_count}" -gt 1 ]]; then
  echo "❌ hay ${sec_count} archivos cc-tableflow-rbac-*.yaml; debe haber exactamente 1"
  errors=$((errors + 1))
else
  sa="$(yq -r '.tableflow_rbac."service-account" // ""' "${SEC_YAML}")"
  if [[ -z "${sa}" ]]; then
    echo "❌ ${SEC_YAML}: tableflow_rbac.service-account vacío"
    errors=$((errors + 1))
  elif [[ ! "${sa}" =~ ${SA_RE} ]]; then
    echo "❌ ${SEC_YAML}: service-account='${sa}' inválido (${SA_RE})"
    errors=$((errors + 1))
  fi
  # roles: debe coincidir exactamente con lo que emite el codegen (contrato enforceable)
  got_roles="$(yq -r '.tableflow_rbac.roles // [] | .[]' "${SEC_YAML}" | sort -u)"
  if [[ "${got_roles}" != "${REQUIRED_ROLES}" ]]; then
    echo "❌ ${SEC_YAML}: roles debe ser exactamente CloudClusterAdmin, Assigner, DeveloperRead (got: $(echo "${got_roles}" | tr '\n' ','))"
    errors=$((errors + 1))
  fi
fi

seen_pi=""
seen_pi_safe=""
declare -a PI_CLOUD_BY_NAME=()
n_pi="$(yq -r '.provider_integrations | length // 0' "${PI_FILE}")"
if [[ "${n_pi}" -eq 0 ]]; then
  echo "❌ provider_integrations[] vacío"; errors=$((errors + 1))
fi
i=0
while [[ "${i}" -lt "${n_pi}" ]]; do
  dn="$(yq -r ".provider_integrations[$i].\"display-name\" // \"\"" "${PI_FILE}")"
  cloud="$(yq -r ".provider_integrations[$i].cloud // \"\"" "${PI_FILE}")"
  [[ -n "${dn}" ]] || { echo "❌ provider[$i]: display-name vacío"; errors=$((errors + 1)); i=$((i + 1)); continue; }
  if [[ ! "${dn}" =~ ${NAME_RE} ]]; then
    echo "❌ provider[$i]: display-name='${dn}' charset inválido (${NAME_RE})"
    errors=$((errors + 1))
  fi
  if echo "${seen_pi}" | grep -qxF "${dn}"; then
    echo "❌ provider display-name duplicado: ${dn}"; errors=$((errors + 1))
  else
    seen_pi="${seen_pi}${dn}"$'\n'
  fi
  s="$(safe "${dn}")"
  if echo "${seen_pi_safe}" | grep -qxF "${s}"; then
    echo "❌ provider safe() colisión: '${dn}' → ${s}"; errors=$((errors + 1))
  else
    seen_pi_safe="${seen_pi_safe}${s}"$'\n'
  fi
  if [[ "${cloud}" != "azure" && "${cloud}" != "aws" && "${cloud}" != "gcp" ]]; then
    echo "❌ provider[$i]: cloud=${cloud} (azure|aws|gcp)"; errors=$((errors + 1))
  fi
  # map name→cloud via parallel arrays (bash 3.2)
  PI_CLOUD_BY_NAME+=("${dn}=${cloud}")
  i=$((i + 1))
done

pi_cloud() {
  local want="$1" entry
  for entry in "${PI_CLOUD_BY_NAME[@]+"${PI_CLOUD_BY_NAME[@]}"}"; do
    if [[ "${entry%%=*}" == "${want}" ]]; then
      echo "${entry#*=}"
      return 0
    fi
  done
  echo ""
}

seen_cat=""
seen_cat_safe=""
seen_type=""
n_cat="$(yq -r '.catalog_integrations | length // 0' "${CAT_FILE}")"
i=0
while [[ "${i}" -lt "${n_cat}" ]]; do
  dn="$(yq -r ".catalog_integrations[$i].\"display-name\" // \"\"" "${CAT_FILE}")"
  ctype="$(yq -r ".catalog_integrations[$i].type // \"\"" "${CAT_FILE}")"
  [[ -n "${dn}" ]] || { echo "❌ catalog[$i]: display-name vacío"; errors=$((errors + 1)); i=$((i + 1)); continue; }
  if [[ ! "${dn}" =~ ${NAME_RE} ]]; then
    echo "❌ catalog[$i]: display-name='${dn}' charset inválido (${NAME_RE})"
    errors=$((errors + 1))
  fi
  if echo "${seen_cat}" | grep -qxF "${dn}"; then
    echo "❌ catalog display-name duplicado: ${dn}"; errors=$((errors + 1))
  else
    seen_cat="${seen_cat}${dn}"$'\n'
  fi
  s="$(safe "${dn}")"
  if echo "${seen_cat_safe}" | grep -qxF "${s}"; then
    echo "❌ catalog safe() colisión: '${dn}' → ${s}"; errors=$((errors + 1))
  else
    seen_cat_safe="${seen_cat_safe}${s}"$'\n'
  fi
  if [[ "${ctype}" == "gravitino" ]]; then
    echo "❌ catalog[$i]: type=gravitino no soportado por confluent_catalog_integration (usar federación fuera de Tableflow sync)"
    errors=$((errors + 1))
  elif [[ ! "${ctype}" =~ ${ALLOWED_CAT} ]]; then
    echo "❌ catalog[$i]: type=${ctype} (aws_glue|unity|snowflake_open_catalog|biglake)"
    errors=$((errors + 1))
  else
    if echo "${seen_type}" | grep -qxF "${ctype}"; then
      echo "❌ catalog type duplicado en el cluster: ${ctype} (máx. 1 por tipo)"
      errors=$((errors + 1))
    else
      seen_type="${seen_type}${ctype}"$'\n'
    fi
  fi
  if [[ "${ctype}" == "aws_glue" ]]; then
    pi="$(yq -r ".catalog_integrations[$i].\"provider-integration\" // \"\"" "${CAT_FILE}")"
    if [[ -z "${pi}" ]]; then
      echo "❌ catalog[$i]: provider-integration requerido para aws_glue"; errors=$((errors + 1))
    else
      pc="$(pi_cloud "${pi}")"
      if [[ -z "${pc}" ]]; then
        echo "❌ catalog[$i]: provider-integration '${pi}' no está en cc-provider-integration.yaml"
        errors=$((errors + 1))
      elif [[ "${pc}" != "aws" ]]; then
        echo "❌ catalog[$i]: aws_glue requiere PI cloud: aws (got cloud=${pc} name=${pi})"
        errors=$((errors + 1))
      fi
    fi
  fi
  if [[ "${ctype}" == "unity" ]]; then
    we="$(yq -r ".catalog_integrations[$i].\"workspace-endpoint\" // \"\"" "${CAT_FILE}")"
    cn="$(yq -r ".catalog_integrations[$i].\"catalog-name\" // \"\"" "${CAT_FILE}")"
    if [[ -z "${we}" || -z "${cn}" ]]; then
      echo "❌ catalog[$i]: unity requiere workspace-endpoint y catalog-name"; errors=$((errors + 1))
    else
      [[ "${we}" =~ ${HTTPS_RE} ]] || { echo "❌ catalog[$i]: workspace-endpoint debe ser https://…"; errors=$((errors + 1)); }
      hcl_safe "${we}" "catalog[$i] workspace-endpoint" || errors=$((errors + 1))
      [[ "${cn}" =~ ${NAME_RE} ]] || { echo "❌ catalog[$i]: catalog-name charset inválido"; errors=$((errors + 1)); }
      hcl_safe "${cn}" "catalog[$i] catalog-name" || errors=$((errors + 1))
    fi
  fi
  if [[ "${ctype}" == "biglake" ]]; then
    pi="$(yq -r ".catalog_integrations[$i].\"provider-integration\" // \"\"" "${CAT_FILE}")"
    proj="$(yq -r ".catalog_integrations[$i].\"gcp-project-id\" // \"\"" "${CAT_FILE}")"
    cn="$(yq -r ".catalog_integrations[$i].\"catalog-name\" // \"\"" "${CAT_FILE}")"
    ns="$(yq -r ".catalog_integrations[$i].\"custom-namespace\" // \"\"" "${CAT_FILE}")"
    if [[ -z "${pi}" || -z "${proj}" || -z "${cn}" ]]; then
      echo "❌ catalog[$i]: biglake requiere provider-integration, gcp-project-id y catalog-name"; errors=$((errors + 1))
    else
      pc="$(pi_cloud "${pi}")"
      if [[ -z "${pc}" ]]; then
        echo "❌ catalog[$i]: provider-integration '${pi}' no está en cc-provider-integration.yaml"
        errors=$((errors + 1))
      elif [[ "${pc}" != "gcp" ]]; then
        echo "❌ catalog[$i]: biglake requiere PI cloud: gcp (got cloud=${pc} name=${pi})"
        errors=$((errors + 1))
      fi
      [[ "${proj}" =~ ${GCP_PROJECT_RE} ]] || { echo "❌ catalog[$i]: gcp-project-id='${proj}' inválido"; errors=$((errors + 1)); }
      hcl_safe "${proj}" "catalog[$i] gcp-project-id" || errors=$((errors + 1))
      [[ "${cn}" =~ ${NAME_RE} ]] || { echo "❌ catalog[$i]: catalog-name charset inválido"; errors=$((errors + 1)); }
      hcl_safe "${cn}" "catalog[$i] catalog-name" || errors=$((errors + 1))
      if [[ -n "${ns}" ]]; then
        [[ "${ns}" =~ ${NAME_RE} ]] || { echo "❌ catalog[$i]: custom-namespace charset inválido"; errors=$((errors + 1)); }
        hcl_safe "${ns}" "catalog[$i] custom-namespace" || errors=$((errors + 1))
      fi
    fi
  fi
  if [[ "${ctype}" == "snowflake_open_catalog" ]]; then
    ep="$(yq -r ".catalog_integrations[$i].endpoint // \"\"" "${CAT_FILE}")"
    wh="$(yq -r ".catalog_integrations[$i].warehouse // \"\"" "${CAT_FILE}")"
    sc="$(yq -r ".catalog_integrations[$i].\"allowed-scope\" // \"\"" "${CAT_FILE}")"
    if [[ -z "${ep}" || -z "${wh}" || -z "${sc}" ]]; then
      echo "❌ catalog[$i]: snowflake requiere endpoint, warehouse, allowed-scope"; errors=$((errors + 1))
    else
      [[ "${ep}" =~ ${HTTPS_RE} ]] || { echo "❌ catalog[$i]: endpoint debe ser https://…"; errors=$((errors + 1)); }
      hcl_safe "${ep}" "catalog[$i] endpoint" || errors=$((errors + 1))
      [[ "${wh}" =~ ${NAME_RE} ]] || { echo "❌ catalog[$i]: warehouse charset inválido"; errors=$((errors + 1)); }
      hcl_safe "${wh}" "catalog[$i] warehouse" || errors=$((errors + 1))
      [[ "${sc}" =~ ${SCOPE_RE} ]] || { echo "❌ catalog[$i]: allowed-scope charset inválido"; errors=$((errors + 1)); }
      hcl_safe "${sc}" "catalog[$i] allowed-scope" || errors=$((errors + 1))
    fi
  fi
  i=$((i + 1))
done

[[ "${errors}" -eq 0 ]] || { echo "❌ validate cluster tableflow: ${errors} error(es)"; exit 1; }
echo "OK tableflow cluster dir=${DIR} providers=${n_pi} catalogs=${n_cat}"
