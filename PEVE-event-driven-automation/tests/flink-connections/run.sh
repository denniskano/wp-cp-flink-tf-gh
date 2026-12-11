#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VALIDATE="${ROOT}/stacks/flink-connections/scripts/validate-yaml.sh"
GEN="${ROOT}/stacks/flink-connections/scripts/gen_conn_flink_dinamic.sh"
BUILD_SECRETS="${ROOT}/stacks/flink-connections/scripts/build-connection-secrets.sh"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "${OUT}"' EXIT

ok() { echo "OK  $*"; }
fail() { echo "FAIL $*"; exit 1; }

if ! yq --version 2>/dev/null | grep -q 'mikefarah'; then
  fail "falta yq de mikefarah v4 (https://github.com/mikefarah/yq). Ver tests/README.md"
fi

CONNS="${HERE}/fixtures/PEVE/desa/connections"

echo "== fixtures: debe pasar =="
"${VALIDATE}" "${CONNS}" || fail "fixtures"
ok "fixtures"

echo "== sin YAML (fixtures-empty): debe fallar =="
if "${VALIDATE}" "${HERE}/fixtures-empty"; then
  fail "sin cc-flink-connections.yaml debió fallar"
fi
ok "sin YAML bloqueado"

echo "== connections: [] : debe pasar (baja total) =="
EMPTY_LIST="$(mktemp -d)"
echo 'connections: []' > "${EMPTY_LIST}/cc-flink-connections.yaml"
"${VALIDATE}" "${EMPTY_LIST}" || { rm -rf "${EMPTY_LIST}"; fail "lista vacía debió pasar"; }
rm -rf "${EMPTY_LIST}"
ok "lista vacía OK"

echo "== connections/ ausente: debe fallar =="
if "${VALIDATE}" "${HERE}/fixtures-missing-dir"; then
  fail "dir ausente debió fallar"
fi
ok "dir ausente bloqueado"

echo "== YAML con nombre incorrecto: debe fallar =="
BAD_DIR="$(mktemp -d)"
echo 'connections: []' > "${BAD_DIR}/other.yaml"
if "${VALIDATE}" "${BAD_DIR}"; then
  rm -rf "${BAD_DIR}"
  fail "YAML con nombre distinto debió fallar"
fi
rm -rf "${BAD_DIR}"
ok "solo cc-flink-connections.yaml"

echo "== connection-name duplicado: debe fallar =="
DUP_DIR="$(mktemp -d)"
cat > "${DUP_DIR}/cc-flink-connections.yaml" <<'EOF'
connections:
  - connection-name: same-name
    type: OPENAI
    endpoint: "https://api.openai.com/v1/embeddings"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: K1
  - connection-name: same-name
    type: OPENAI
    endpoint: "https://api.openai.com/v1/embeddings"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: K2
EOF
if "${VALIDATE}" "${DUP_DIR}"; then
  rm -rf "${DUP_DIR}"
  fail "duplicado debió fallar"
fi
rm -rf "${DUP_DIR}"
ok "unicidad connection-name"

echo "== colisión SAFE (my-conn vs my_conn): debe fallar =="
COL_DIR="$(mktemp -d)"
cat > "${COL_DIR}/cc-flink-connections.yaml" <<'EOF'
connections:
  - connection-name: my-conn
    type: OPENAI
    endpoint: "https://api.openai.com/v1/embeddings"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: K1
  - connection-name: my_conn
    type: OPENAI
    endpoint: "https://api.openai.com/v1/embeddings"
    compute-pool: CP_AZC_EU2_DES_PEVE_01
    provider-secret: K2
EOF
if "${VALIDATE}" "${COL_DIR}"; then
  rm -rf "${COL_DIR}"
  fail "colisión SAFE debió fallar"
fi
rm -rf "${COL_DIR}"
ok "colisión PROVIDER_KEY"

echo "== codegen gen_conn_flink_dinamic.sh =="
if ! command -v yq >/dev/null || ! command -v envsubst >/dev/null; then
  echo "⏭️  yq/envsubst no instalados; se omite prueba de codegen"
else
  (
    cd "${ROOT}"
    "${GEN}" "${CONNS}" "${OUT}"
  ) || fail "codegen"
  [[ -f "${OUT}/conn_flink.tf" ]] || fail "no se escribió conn_flink.tf"
  [[ -f "${OUT}/data_cp_flink.tf" ]] || fail "no se escribió data_cp_flink.tf"
  [[ -f "${OUT}/data_sa_flink.tf" ]] || fail "no se escribió data_sa_flink.tf"
  grep -q 'azureopenai-embed-des' "${OUT}/conn_flink.tf" || fail "connection-name ausente"
  grep -q 'AZUREOPENAI' "${OUT}/conn_flink.tf" || fail "type ausente"
  grep -q 'CP_AZC_EU2_DES_PEVE_01' "${OUT}/data_cp_flink.tf" || fail "compute-pool ausente"
  ok "codegen conn_flink.tf"

  MISS="$(mktemp -d)"
  if "${GEN}" "${MISS}" "${OUT}"; then
    rm -rf "${MISS}"
    fail "codegen sin YAML debió fallar"
  fi
  rm -rf "${MISS}"
  ok "codegen falta YAML = exit 1"

  export PROVIDER_KEY_AZUREOPENAI_EMBED_DES="test-secret-value"
  secrets_json="$("${BUILD_SECRETS}" "${CONNS}")" || fail "build-connection-secrets"
  echo "${secrets_json}" | jq -e '."azureopenai-embed-des" == "test-secret-value"' >/dev/null \
    || fail "connection_secrets JSON"
  ok "build-connection-secrets"

  if PROVIDER_KEY_AZUREOPENAI_EMBED_DES= "${BUILD_SECRETS}" "${CONNS}"; then
    fail "build-connection-secrets sin env debió fallar"
  fi
  ok "build-connection-secrets falla sin secret"
fi

echo "tests/flink-connections: OK"
