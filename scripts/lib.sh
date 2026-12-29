#!/usr/bin/env bash
# Shared settings and helpers for the lab scripts. Source this; do not run it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAB_DIR="${ROOT}/.lab"                 # generated material (keys, certs, SBOMs); git-ignored
TLS_DIR="${LAB_DIR}/tls"
CLUSTER_NAME="supplychain-lab"
REG_NAME="kind-registry"
REG_HOST_PORT="5001"
# One registry, two names: the host pushes via localhost:5001, while the
# cluster (nodes and Kyverno) reaches it as kind-registry:5000 on the docker
# network. Both are served over TLS by a lab-only CA (see lab-up.sh).
REG_PUSH="localhost:${REG_HOST_PORT}/inventory-api"
REG_CLUSTER_HOST="${REG_NAME}:5000"
REG_CLUSTER="${REG_CLUSTER_HOST}/inventory-api"

# Pinned versions (verified when this lab was written; bump deliberately).
KYVERNO_CHART_VERSION="3.10.0"
REGISTRY_IMAGE="registry:3@sha256:b16f50434f3fc0f545c4b340b166b0d80f229c027859729bff1407396d006586"

KEY="${LAB_DIR}/cosign.key"
PUB="${LAB_DIR}/cosign.pub"

# Make the host-side tools trust the lab CA (only affects these processes).
export COSIGN_REGISTRY_CACERT="${TLS_DIR}/ca.crt"
export SYFT_REGISTRY_CA_CERT="${TLS_DIR}/ca.crt"
export GRYPE_REGISTRY_CA_CERT="${TLS_DIR}/ca.crt"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m PASS\033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m FAIL\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

need() {
  local t
  for t in "$@"; do command -v "$t" >/dev/null 2>&1 || die "missing required tool: $t"; done
}
