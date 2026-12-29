#!/usr/bin/env bash
# Verify-then-deploy: re-verifies the 'good' image from the host (same checks
# as CI), then applies the lab overlay by DIGEST. Kyverno re-verifies at
# admission, so a bad image is stopped twice, by independent code paths.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need kubectl cosign jq curl

[ -f "${LAB_DIR}/good.digest" ] || die "no 'good' fixture; run: make fixtures"
DIGEST="$(cat "${LAB_DIR}/good.digest")"
[[ "${DIGEST}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "bad digest in ${LAB_DIR}/good.digest"

log "Gate 1: verify signature, SBOM and provenance from the host"
MODE=key PUB="${PUB}" IMAGE="${REG_PUSH}" DIGEST="${DIGEST}" "${ROOT}/scripts/verify.sh" | tail -n 3

log "Gate 2: deploy by digest; Kyverno verifies again at admission"
kubectl kustomize "${ROOT}/deploy/overlays/lab" | sed "s|__IMAGE_DIGEST__|${DIGEST}|g" | kubectl apply -f -
kubectl -n inventory rollout status deploy/inventory-api --timeout=180s

log "Running image: $(kubectl -n inventory get deploy inventory-api -o jsonpath='{.spec.template.spec.containers[0].image}')"

log "Smoke test through a port-forward"
kubectl -n inventory port-forward svc/inventory-api 18081:80 >/dev/null 2>&1 &
PF_API=$!
kubectl -n inventory port-forward svc/inventory-api-admin 19091:9090 >/dev/null 2>&1 &
PF_ADMIN=$!
trap 'kill ${PF_API} ${PF_ADMIN} 2>/dev/null || true' EXIT
for _ in $(seq 1 20); do curl -fs localhost:19091/readyz >/dev/null 2>&1 && break; sleep 0.5; done

curl -fs localhost:19091/readyz >/dev/null || die "readyz failed"
id="$(curl -fs -X POST localhost:18081/v1/items -d '{"name":"smoke","quantity":1}' | jq -r .id)"
[ -n "${id}" ] && curl -fs "localhost:18081/v1/items/${id}" >/dev/null || die "API smoke test failed"
ok "API and admin endpoints respond; version: $(curl -fs localhost:19091/version)"
