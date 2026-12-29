#!/usr/bin/env bash
# Build one image variant, push it to the lab registry, and (depending on the
# variant) generate an SBOM, scan it, sign it and attach attestations.
#
#   build-sign.sh good       signed + SBOM attestation + SLSA-style provenance
#   build-sign.sh noprov     signed + SBOM attestation, NO provenance
#   build-sign.sh wrongkey   fully attested, but signed by an untrusted key
#   build-sign.sh badsource  fully signed, but provenance says it was built from a feature branch
#   build-sign.sh unsigned   pushed with nothing attached
#
# LAB ONLY. Real releases are signed keylessly by CI (see .github/workflows).
# The "provenance" here is SELF-ATTESTED so the admission policy can be
# exercised offline: it is NOT genuine SLSA provenance, because no isolated
# builder produced it.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need docker cosign syft grype jq

VARIANT="${1:-good}"
case "${VARIANT}" in good|noprov|wrongkey|unsigned|badsource) ;; *) die "unknown variant: ${VARIANT}" ;; esac

GRYPE_FAIL_ON="${GRYPE_FAIL_ON:-high}"
mkdir -p "${LAB_DIR}"
export COSIGN_PASSWORD=""          # lab keys are unencrypted; never do this for real keys

gen_key() {  # gen_key <prefix>
  if [ ! -f "${LAB_DIR}/$1.key" ]; then
    log "Generating lab key pair: $1"
    (cd "${LAB_DIR}" && COSIGN_PASSWORD="" cosign generate-key-pair --output-key-prefix "$1" >/dev/null)
  fi
}
gen_key cosign
gen_key untrusted

# 1. Build and push. Distinct VERSION per variant guarantees distinct digests.
log "Building variant '${VARIANT}'"
docker buildx build \
  --provenance=false --sbom=false \
  --build-arg "VERSION=lab-${VARIANT}" \
  --build-arg "COMMIT=$(git -C "${ROOT}" rev-parse HEAD 2>/dev/null || echo unknown)" \
  --metadata-file "${LAB_DIR}/${VARIANT}.build.json" \
  --tag "${REG_PUSH}:${VARIANT}" --push "${ROOT}/app" >/dev/null

DIGEST="$(jq -r '."containerimage.digest"' "${LAB_DIR}/${VARIANT}.build.json")"
[[ "${DIGEST}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "could not resolve digest (got '${DIGEST}')"
REF="${REG_PUSH}@${DIGEST}"
echo "${DIGEST}" > "${LAB_DIR}/${VARIANT}.digest"
log "Pushed ${REF}"

[ "${VARIANT}" = "unsigned" ] && { log "Left unsigned on purpose"; exit 0; }

# 2. SBOM + vulnerability gate.
SBOM="${LAB_DIR}/${VARIANT}.sbom.spdx.json"
log "Generating SBOM (Syft)"
syft "registry:${REF}" -o spdx-json="${SBOM}" -q
log "Scanning SBOM (Grype, fail on >= ${GRYPE_FAIL_ON})"
grype "sbom:${SBOM}" --fail-on "${GRYPE_FAIL_ON}" -q

# 3. Sign + attest.
SIGN_KEY="${KEY}"
[ "${VARIANT}" = "wrongkey" ] && SIGN_KEY="${LAB_DIR}/untrusted.key"
# Do NOT publish lab signatures to the public Rekor log. Cosign v3 only accepts
# --tlog-upload=false together with --use-signing-config=false.
COSIGN_FLAGS=(--yes --key "${SIGN_KEY}" --use-signing-config=false --tlog-upload=false)

log "Signing image"
cosign sign "${COSIGN_FLAGS[@]}" "${REF}"
log "Attaching SBOM attestation"
cosign attest "${COSIGN_FLAGS[@]}" --type spdxjson --predicate "${SBOM}" "${REF}"

if [ "${VARIANT}" != "noprov" ]; then
  PRED="${LAB_DIR}/${VARIANT}.provenance.json"
  SRC_REF="refs/heads/main"
  [ "${VARIANT}" = "badsource" ] && SRC_REF="refs/heads/feature-x"
  SRC_COMMIT="$(git -C "${ROOT}" rev-parse HEAD 2>/dev/null || echo 0000000000000000000000000000000000000000)"
  jq -n --arg digest "${DIGEST#sha256:}" --arg commit "${SRC_COMMIT}" --arg ref "${SRC_REF}" '{
    builder: { id: "https://lab.local/self-attested-builder" },
    buildType: "https://lab.local/docker-buildx@v1",
    invocation: { configSource: {
      uri: ("git+https://github.com/lab-org/supplychain-lab@" + $ref),
      digest: { sha1: $commit }, entryPoint: ".github/workflows/release.yml" } },
    metadata: { buildInvocationId: "lab-local", completeness: { parameters: false, environment: false, materials: false } },
    materials: [ { uri: "git+https://github.com/lab-org/supplychain-lab", digest: { sha1: $commit } } ]
  }' > "${PRED}"
  log "Attaching provenance attestation (self-attested, lab only)"
  cosign attest "${COSIGN_FLAGS[@]}" --type slsaprovenance --predicate "${PRED}" "${REF}"
fi

log "Variant '${VARIANT}' ready: ${REF}"
