#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
V_TOPICS="${ROOT}/stacks/tableflow/scripts/validate-topics-yaml.sh"
V_CLUSTER="${ROOT}/stacks/tableflow/scripts/validate-cluster-yaml.sh"
G_TOPICS="${ROOT}/stacks/tableflow/scripts/gen_tableflow_topics_dinamic.sh"
G_CLUSTER="${ROOT}/stacks/tableflow/scripts/gen_tableflow_cluster_dinamic.sh"
COLLECT="${ROOT}/stacks/tableflow/scripts/collect-catalog-vault-paths.sh"
BUILD="${ROOT}/stacks/tableflow/scripts/build-catalog-secrets.sh"
OUT="$(mktemp -d)"
trap 'rm -rf "${OUT}"' EXIT

ok() { echo "OK  $*"; }
fail() { echo "FAIL $*"; exit 1; }

if ! yq --version 2>/dev/null | grep -q 'mikefarah'; then
  fail "falta yq de mikefarah v4 (https://github.com/mikefarah/yq). macOS: brew install yq · Windows: winget install --id MikeFarah.yq"
fi

TOPICS="${HERE}/fixtures/PEVE/desa/tableflow"
CLUSTER="${HERE}/fixtures/clusters/azure_eu2_kafka01/desa/tableflow"
SEC_FIXTURE="${HERE}/fixtures/clusters/azure_eu2_kafka01/desa/security/cc-tableflow-rbac-des.yaml"

mk_cluster_case() {
  local root="$1"
  mkdir -p "${root}/tableflow" "${root}/security"
  cp "${CLUSTER}/cc-provider-integration.yaml" "${root}/tableflow/"
  cp "${SEC_FIXTURE}" "${root}/security/"
}

echo "== fixtures topics =="
"${V_TOPICS}" "${TOPICS}" || fail "topics validate"
ok "topics validate"

echo "== fixtures cluster =="
"${V_CLUSTER}" "${CLUSTER}" || fail "cluster validate"
ok "cluster validate"

echo "== managed storage rechazado =="
BAD="$(mktemp -d)"
cat > "${BAD}/cc-tableflow.yaml" <<'EOF'
tableflow_topics:
  - topic-name: t1
    table-formats: [ICEBERG]
    storage:
      mode: managed
      cloud: azure
      storage-account: x
      container: y
      provider-integration: peve-tableflow-byos-des
EOF
if "${V_TOPICS}" "${BAD}"; then rm -rf "${BAD}"; fail "managed debió fallar"; fi
rm -rf "${BAD}"
ok "solo byos"

echo "== safe() colisión topics =="
BAD="$(mktemp -d)"
cat > "${BAD}/cc-tableflow.yaml" <<'EOF'
tableflow_topics:
  - topic-name: t-one
    table-formats: [ICEBERG]
    storage:
      mode: byos
      cloud: azure
      storage-account: stpeu2pevedatalaked01
      container: tableflow-peve
      provider-integration: peve-tableflow-byos-des
  - topic-name: t_one
    table-formats: [ICEBERG]
    storage:
      mode: byos
      cloud: azure
      storage-account: stpeu2pevedatalaked01
      container: tableflow-peve
      provider-integration: peve-tableflow-byos-des
EOF
if "${V_TOPICS}" "${BAD}"; then rm -rf "${BAD}"; fail "safe colisión debió fallar"; fi
rm -rf "${BAD}"
ok "safe() topics"

echo "== gravitino rechazado =="
BADC_ROOT="$(mktemp -d)"
mk_cluster_case "${BADC_ROOT}"
cat > "${BADC_ROOT}/tableflow/cc-catalog.yaml" <<'EOF'
catalog_integrations:
  - display-name: g1
    type: gravitino
EOF
if "${V_CLUSTER}" "${BADC_ROOT}/tableflow"; then rm -rf "${BADC_ROOT}"; fail "gravitino debió fallar"; fi
rm -rf "${BADC_ROOT}"
ok "gravitino bloqueado"

echo "== type catalog duplicado =="
BAD2_ROOT="$(mktemp -d)"
mk_cluster_case "${BAD2_ROOT}"
cat > "${BAD2_ROOT}/tableflow/cc-catalog.yaml" <<'EOF'
catalog_integrations:
  - display-name: u1
    type: unity
    workspace-endpoint: "https://adb.example"
    catalog-name: main
  - display-name: u2
    type: unity
    workspace-endpoint: "https://adb.example"
    catalog-name: main
EOF
if "${V_CLUSTER}" "${BAD2_ROOT}/tableflow"; then rm -rf "${BAD2_ROOT}"; fail "duplicate type debió fallar"; fi
rm -rf "${BAD2_ROOT}"
ok "1 type por cluster"

echo "== aws_glue + PI azure rechazado =="
BAD3_ROOT="$(mktemp -d)"
mk_cluster_case "${BAD3_ROOT}"
cat > "${BAD3_ROOT}/tableflow/cc-catalog.yaml" <<'EOF'
catalog_integrations:
  - display-name: glue-bad
    type: aws_glue
    provider-integration: peve-tableflow-byos-des
EOF
if "${V_CLUSTER}" "${BAD3_ROOT}/tableflow"; then rm -rf "${BAD3_ROOT}"; fail "glue+azure debió fallar"; fi
rm -rf "${BAD3_ROOT}"
ok "glue requiere PI aws"

echo "== display-name charset =="
BAD4_ROOT="$(mktemp -d)"
mk_cluster_case "${BAD4_ROOT}"
cat > "${BAD4_ROOT}/tableflow/cc-catalog.yaml" <<'EOF'
catalog_integrations:
  - display-name: "bad/name"
    type: unity
    workspace-endpoint: "https://adb.example"
    catalog-name: main
EOF
if "${V_CLUSTER}" "${BAD4_ROOT}/tableflow"; then rm -rf "${BAD4_ROOT}"; fail "charset debió fallar"; fi
rm -rf "${BAD4_ROOT}"
ok "charset display-name"

echo "== SA charset + roles exactos =="
BAD5_ROOT="$(mktemp -d)"
mk_cluster_case "${BAD5_ROOT}"
cp "${CLUSTER}/cc-catalog.yaml" "${BAD5_ROOT}/tableflow/"
cat > "${BAD5_ROOT}/security/cc-tableflow-rbac-des.yaml" <<'EOF'
tableflow_rbac:
  service-account: "evil; injection"
  roles: [CloudClusterAdmin]
EOF
if "${V_CLUSTER}" "${BAD5_ROOT}/tableflow"; then rm -rf "${BAD5_ROOT}"; fail "SA/roles debió fallar"; fi
rm -rf "${BAD5_ROOT}"
ok "SA/roles contract"

echo "== codegen =="
if ! command -v yq >/dev/null || ! command -v envsubst >/dev/null || ! command -v jq >/dev/null; then
  echo "⏭️  yq/envsubst/jq ausentes; omito codegen"
else
  "${G_TOPICS}" "${TOPICS}" "${OUT}" || fail "gen topics"
  grep -q 'azc-peve-transaction' "${OUT}/tableflow_topics.tf" || fail "topic ausente"
  grep -q 'azure_data_lake_storage_gen_2' "${OUT}/tableflow_topics.tf" || fail "azure byos ausente"
  grep -q 'peve-tableflow-byos-des' "${OUT}/data_provider_integration.tf" || fail "pi ausente"
  grep -q 'confluent_provider_integration_setup' "${OUT}/data_provider_integration.tf" || fail "azure debe usar setup DS"
  grep -q 'data.confluent_provider_integration_setup.pi_' "${OUT}/tableflow_topics.tf" || fail "topic azure PI ref"
  ok "gen topics"

  OUT2="$(mktemp -d)"
  "${G_CLUSTER}" "${CLUSTER}" "${OUT2}" || fail "gen cluster"
  grep -q 'confluent_catalog_integration' "${OUT2}/catalog_integrations.tf" || fail "catalog ausente"
  grep -q 'unity' "${OUT2}/catalog_integrations.tf" || fail "unity ausente"
  grep -q 'depends_on' "${OUT2}/catalog_integrations.tf" || fail "catalog sin depends_on RBAC"
  grep -q 'confluent_provider_integration_setup' "${OUT2}/data_provider_integration.tf" || fail "cluster azure setup DS"
  grep -q 'CloudClusterAdmin' "${OUT2}/rbac_tableflow.tf" || fail "rbac ausente"
  grep -q 'sa_tableflow' "${OUT2}/data_sa_tableflow.tf" || fail "sa ausente"
  grep -q 'provider-integration=${data.' "${OUT2}/rbac_tableflow.tf" || fail "Assigner CRN debe interpolar data.…id"
  grep -q 'provider-integration=data\.' "${OUT2}/rbac_tableflow.tf" && fail "Assigner CRN literal (sin \${})"
  rm -rf "${OUT2}"
  ok "gen cluster"
fi

echo "== catalog secrets (unity → vault paths) =="
paths="$("${COLLECT}" "${CLUSTER}" dev peve)"
echo "${paths}" | grep -q 'CATALOG_CLIENT_ID_UNITY_PEVE_DES' || fail "collect unity"
echo "${paths}" | grep -q 'tableflow/catalogs/unity-peve-des' || fail "collect path"
ok "collect unity paths"

echo "tests/tableflow: OK"
