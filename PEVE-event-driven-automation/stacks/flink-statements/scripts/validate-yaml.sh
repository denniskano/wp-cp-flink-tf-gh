#!/usr/bin/env bash
# Valida existencia de YAML Flink statements (no la forma; eso sería JSON Schema).
# Uso: validate-yaml.sh <statements_dir> <security_dir> <action>
set -euo pipefail

STATEMENTS_DIR="${1:?statements_dir}"
SECURITY_DIR="${2:?security_dir}"
ACTION="${3:?action}"

count_yaml() {
  local dir="$1"
  if [[ ! -d "${dir}" ]]; then
    echo 0
    return
  fi
  find "${dir}" -maxdepth 1 -type f -name '*.yaml' | wc -l | tr -d ' '
}

if [[ ! -d "${STATEMENTS_DIR}" ]]; then
  if [[ "${ACTION}" == "destroy" ]]; then
    echo "statement/ ausente; destroy continúa."
    exit 0
  fi
  echo "❌ no existe ${STATEMENTS_DIR}"
  exit 1
fi

DDL_N="$(count_yaml "${STATEMENTS_DIR}/ddl")"
DML_N="$(count_yaml "${STATEMENTS_DIR}/dml")"
TOTAL=$((DDL_N + DML_N))

if [[ "${TOTAL}" -eq 0 && "${ACTION}" != "destroy" ]]; then
  echo "❌ statement/ddl y dml sin YAML"
  exit 1
fi

if [[ ! -d "${SECURITY_DIR}" && "${ACTION}" != "destroy" ]]; then
  echo "❌ no existe ${SECURITY_DIR}"
  exit 1
fi

# apply: managed | ignore | once (omitir = managed). Igual que flink-v1.
while IFS= read -r yf; do
  apply_val="$(grep -E '^apply:' "${yf}" | head -1 | awk -F: '{print $2}' | tr -d ' "' | tr '[:upper:]' '[:lower:]' || true)"
  [[ -z "${apply_val}" ]] && continue
  case "${apply_val}" in
    managed|ignore|once) ;;
    *)
      echo "❌ apply inválido en ${yf}: ${apply_val} (managed|ignore|once)"
      exit 1
      ;;
  esac
done < <(find "${STATEMENTS_DIR}/ddl" "${STATEMENTS_DIR}/dml" -maxdepth 1 -type f -name '*.yaml' 2>/dev/null)

echo "OK statements ddl=${DDL_N} dml=${DML_N} security_dir=${SECURITY_DIR}"
