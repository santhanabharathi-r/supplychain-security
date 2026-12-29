#!/usr/bin/env bash
# Removes ONLY what lab-up.sh created: the kind cluster and the lab registry.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need docker kind

log "Deleting kind cluster ${CLUSTER_NAME}"
kind delete cluster --name "${CLUSTER_NAME}" || true
log "Removing registry ${REG_NAME}"
docker rm -f "${REG_NAME}" >/dev/null 2>&1 || true
log "Done. Generated keys in ${LAB_DIR} were kept; delete them with: rm -rf .lab"
