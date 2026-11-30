#!/usr/bin/env bash
# Valida existencia de YAML de compute pools (no la forma).
# Uso: validate-yaml.sh <compute_pools_dir> <action>
set -euo pipefail

DIR="${1:?compute_pools_dir}"
ACTION="${2:?action}"

count_yaml() {
  local dir="$1"
  if [[ ! -d "${dir}" ]]; then
    echo 0
    return
  fi
  find "${dir}" -maxdepth 1 -type f -name '*.yaml' | wc -l | tr -d ' '
}

if [[ ! -d "${DIR}" ]]; then
  if [[ "${ACTION}" == "destroy" ]]; then
    echo "compute-pool/ ausente; destroy continúa."
    exit 0
  fi
  echo "❌ no existe ${DIR}"
  exit 1
fi
N="$(count_yaml "${DIR}")"
if [[ "${N}" -eq 0 && "${ACTION}" != "destroy" ]]; then
  echo "❌ compute-pool/ sin YAML"
  exit 1
fi
echo "OK compute-pool yaml=${N} dir=${DIR}"
