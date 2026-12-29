#!/usr/bin/env bash
# Captures verifiable proof for ONE released image into docs/evidence/.
# Run it against a real release (MODE=keyless) after the GitHub pipeline has
# produced one. The output is the raw tool output; nothing is hand-edited.
#
#   MODE=keyless GITHUB_REPO=owner/repo RELEASE_TAG=v0.0.1 \
#   IMAGE=ghcr.io/owner/repo/inventory-api DIGEST=sha256:... make evidence
#
# (MODE=key with PUB=... is supported for the local lab and is used to test
# this script itself.)
set -euo pipefail

: "${IMAGE:?IMAGE is required}"
: "${DIGEST:?DIGEST is required}"
: "${MODE:?MODE (keyless|key) is required}"
TAG_LABEL="${RELEASE_TAG:-lab}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${ROOT}/docs/evidence"
OUT="${OUT_DIR}/release-${TAG_LABEL}.md"
mkdir -p "${OUT_DIR}"

for t in cosign jq grype; do command -v "$t" >/dev/null || { echo "missing tool: $t" >&2; exit 1; }; done
REF="${IMAGE}@${DIGEST}"

case "${MODE}" in
  keyless)
    : "${GITHUB_REPO:?}"; : "${RELEASE_TAG:?}"
    repo_re="${GITHUB_REPO//./\\.}"
    ID_FLAGS=(--certificate-identity-regexp
      "^https://github\\.com/${repo_re}/\\.github/workflows/release\\.yml@refs/tags/v[0-9]+\\.[0-9]+\\.[0-9]+\$"
      --certificate-oidc-issuer https://token.actions.githubusercontent.com)
    ;;
  key)
    : "${PUB:?}"
    ID_FLAGS=(--key "${PUB}" --insecure-ignore-tlog=true --use-signed-timestamps=false)
    ;;
  *) echo "MODE must be keyless or key" >&2; exit 1 ;;
esac

FAILED=0
run() {  # run <title> <command...>: record the command and its real output
  local title="$1" rc=0; shift
  {
    printf '\n## %s\n\n```\n$ %s\n' "${title}" "$*"
    "$@" 2>&1 || rc=$?
    [ "${rc}" -eq 0 ] || printf '\n[exit status %s]\n' "${rc}"
    printf '```\n'
  } >> "${OUT}"
  [ "${rc}" -eq 0 ] || FAILED=1
}

{
  printf '# Release evidence: %s\n\n' "${TAG_LABEL}"
  printf -- '- Image: `%s`\n- Captured: %s (UTC)\n- Mode: %s\n' \
    "${REF}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${MODE}"
  printf -- '- cosign: %s\n' "$(cosign version 2>&1 | awk '/GitVersion/{print $2}')"
  printf '\nRaw output from the verification tools. Not edited.\n'
} > "${OUT}"

run "Artifacts attached to the image" cosign tree "${REF}"
run "Signature verification (identity pinned)" cosign verify "${ID_FLAGS[@]}" "${REF}"

TMP="$(mktemp -d)"; trap 'rm -rf "${TMP}"' EXIT
if cosign verify-attestation --type spdxjson "${ID_FLAGS[@]}" "${REF}" > "${TMP}/sbom.att" 2>/dev/null; then
  head -n1 "${TMP}/sbom.att" | jq -r .payload | base64 -d | jq '.predicate' > "${TMP}/sbom.json"
  {
    printf '\n## SBOM attestation: verified\n\n'
    printf 'Packages in SBOM: %s\n' "$(jq '.packages | length' "${TMP}/sbom.json")"
    printf '\nFirst 10 packages:\n\n```\n'
    jq -r '.packages[:10][] | "\(.name) \(.versionInfo // "")"' "${TMP}/sbom.json"
    printf '```\n'
  } >> "${OUT}"
  run "Vulnerability scan of the attested SBOM" grype "sbom:${TMP}/sbom.json" --fail-on high
else
  printf '\n## SBOM attestation: NOT VERIFIED\n' >> "${OUT}"
  FAILED=1
fi

if [ "${MODE}" = keyless ]; then
  command -v slsa-verifier >/dev/null || { echo "missing tool: slsa-verifier" >&2; exit 1; }
  run "SLSA provenance verification" slsa-verifier verify-image "${REF}" \
    --source-uri "github.com/${GITHUB_REPO}" --source-tag "${RELEASE_TAG}"
  {
    printf '\n## Provenance statement (decoded)\n\n```\n'
    cosign download attestation "${REF}" 2>/dev/null \
      | jq -r 'select(.payload) | .payload' | base64 -d 2>/dev/null \
      | jq -c 'select(.predicateType | test("slsa.dev/provenance"))' | head -n1 \
      | jq 'del(.predicate.invocation.environment.github_event_payload)
            | .predicate.invocation.environment.github_event_payload = "(omitted here: the full push-event payload, including commit author details, is in the signed attestation)"' 2>/dev/null \
      || echo "(could not decode provenance; run cosign download attestation manually)"
    printf '```\n'
  } >> "${OUT}"
else
  run "Provenance attestation (lab, self-attested)" \
    cosign verify-attestation --type slsaprovenance "${ID_FLAGS[@]}" "${REF}"
fi

if [ "${FAILED}" -ne 0 ]; then
  printf '\n## Result: FAILED\nOne or more checks did not pass. Do not publish this file as evidence.\n' >> "${OUT}"
  echo "FAILED: see ${OUT}" >&2
  exit 1
fi
printf '\n## Result: all checks passed\n' >> "${OUT}"
echo "Wrote ${OUT}"
