#!/usr/bin/env bash
# Admission test suite: proves the cluster ACCEPTS the good image and REJECTS
# each way an image can fail the supply-chain policy. Uses server-side
# dry-run, so nothing is actually created.
#
# A policy you have never seen reject something is an unproven policy.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need kubectl

for v in good noprov wrongkey badsource unsigned; do
  [ -f "${LAB_DIR}/${v}.digest" ] || die "missing fixture '${v}'; run: make fixtures"
done
GOOD="$(cat "${LAB_DIR}/good.digest")"
NOPROV="$(cat "${LAB_DIR}/noprov.digest")"
WRONGKEY="$(cat "${LAB_DIR}/wrongkey.digest")"
BADSOURCE="$(cat "${LAB_DIR}/badsource.digest")"
UNSIGNED="$(cat "${LAB_DIR}/unsigned.digest")"

kubectl apply -f "${ROOT}/deploy/base/namespace.yaml" >/dev/null

pod() {  # pod <image-ref>
  cat <<EOF
apiVersion: v1
kind: Pod
metadata: { name: policy-test, namespace: inventory }
spec:
  automountServiceAccountToken: false
  securityContext: { runAsNonRoot: true, runAsUser: 65532, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: app
      image: $1
      securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
EOF
}

deployment() {  # deployment <image-ref>
  cat <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: { name: policy-test, namespace: inventory }
spec:
  replicas: 1
  selector: { matchLabels: { app: policy-test } }
  template:
    metadata: { labels: { app: policy-test } }
    spec:
      automountServiceAccountToken: false
      securityContext: { runAsNonRoot: true, runAsUser: 65532, seccompProfile: { type: RuntimeDefault } }
      containers:
        - name: app
          image: $1
          securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
EOF
}

PASS=0; FAIL=0
expect() {  # expect <allow|deny> <description> <manifest>
  local want="$1" desc="$2" manifest="$3" out rc=0
  out="$(printf '%s' "${manifest}" | kubectl apply --dry-run=server -f - 2>&1)" || rc=$?
  if [ "${want}" = allow ] && [ "${rc}" -eq 0 ]; then
    ok "ADMITTED as expected: ${desc}"; PASS=$((PASS+1))
  elif [ "${want}" = deny ] && [ "${rc}" -ne 0 ]; then
    ok "DENIED   as expected: ${desc}"
    printf '       reason: %s\n' "$(printf '%s' "${out}" | tr '\n' ' ' | cut -c1-230)"
    PASS=$((PASS+1))
  else
    bad "expected ${want} but got exit ${rc}: ${desc}"
    printf '       output: %s\n' "$(printf '%s' "${out}" | tr '\n' ' ' | cut -c1-400)"
    FAIL=$((FAIL+1))
  fi
}

R="${REG_CLUSTER}"
log "Running admission tests against namespace 'inventory'"
expect allow "signed + SBOM + provenance, by digest (Pod)"      "$(pod "${R}@${GOOD}")"
expect allow "signed + SBOM + provenance, by digest (Deployment)" "$(deployment "${R}@${GOOD}")"
expect deny  "unsigned image"                                    "$(pod "${R}@${UNSIGNED}")"
expect deny  "signed by an UNTRUSTED key"                        "$(pod "${R}@${WRONGKEY}")"
expect deny  "signed but NO provenance attestation"              "$(pod "${R}@${NOPROV}")"
expect deny  "signed + attested, but provenance says feature branch" "$(pod "${R}@${BADSOURCE}")"
expect deny  "good image referenced by TAG, not digest"          "$(pod "${R}:good")"
expect deny  "unsigned image inside a Deployment (autogen rule)" "$(deployment "${R}@${UNSIGNED}")"
expect deny  "unrelated public image (registry allow-list)"      "$(pod "docker.io/library/nginx:latest")"

echo
log "Result: ${PASS} passed, ${FAIL} failed"
[ "${FAIL}" -eq 0 ]
