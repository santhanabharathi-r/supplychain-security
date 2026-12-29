#!/usr/bin/env bash
# Verifies an image the same way the cluster will. Used by the release
# pipeline (MODE=keyless) and by the local lab (MODE=key). Exits non-zero on
# the FIRST failed check. Nothing here trusts the image tag: only the digest.
#
# Required env:
#   IMAGE   repository without tag/digest, e.g. ghcr.io/org/repo/inventory-api
#   DIGEST  sha256:<64 hex>
#   MODE    keyless | key
# keyless also needs: GITHUB_REPO (owner/repo) and RELEASE_TAG (vX.Y.Z)
# key also needs:     PUB (path to the cosign public key)
# Optional: GRYPE_FAIL_ON (default: high)
set -euo pipefail

die() { printf 'VERIFY FAILED: %s\n' "$*" >&2; exit 1; }
step() { printf '\n--- %s\n' "$*"; }

# A missing tool must never be reported as a security finding.
for t in cosign grype jq base64; do
  command -v "$t" >/dev/null 2>&1 || die "required tool not installed: $t (this is a setup error, not a finding)"
done
[ "${MODE:-}" = keyless ] && { command -v slsa-verifier >/dev/null 2>&1 || die "required tool not installed: slsa-verifier (setup error, not a finding)"; }

: "${IMAGE:?IMAGE is required}"
: "${DIGEST:?DIGEST is required}"
: "${MODE:?MODE (keyless|key) is required}"
[[ "${DIGEST}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "DIGEST must be sha256:<64 hex>, got '${DIGEST}'"
REF="${IMAGE}@${DIGEST}"
GRYPE_FAIL_ON="${GRYPE_FAIL_ON:-high}"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT

ISSUER="https://token.actions.githubusercontent.com"

case "${MODE}" in
  keyless)
    : "${GITHUB_REPO:?}"; : "${RELEASE_TAG:?}"
    # Pin WHO may sign: this repo's release workflow, on a release tag.
    # Without pinning identity AND issuer, "signed by someone" proves nothing.
    # The repo name is regex-escaped; "." is the only special char we expect.
    repo_re="${GITHUB_REPO//./\\.}"
    SIGNER_RE="^https://github\\.com/${repo_re}/\\.github/workflows/release\\.yml@refs/tags/v[0-9]+\\.[0-9]+\\.[0-9]+\$"
    COSIGN_ID=(--certificate-identity-regexp "${SIGNER_RE}" --certificate-oidc-issuer "${ISSUER}")
    ;;
  key)
    : "${PUB:?}"
    [ -f "${PUB}" ] || die "public key not found: ${PUB}"
    # Lab signatures are not in a transparency log (see build-sign.sh).
    COSIGN_ID=(--key "${PUB}" --insecure-ignore-tlog=true --use-signed-timestamps=false)
    ;;
  *) die "MODE must be keyless or key" ;;
esac

step "1/4 image signature (${MODE})"
cosign verify "${COSIGN_ID[@]}" "${REF}" > "${WORK}/sig.json" 2>"${WORK}/sig.err" \
  || { cat "${WORK}/sig.err" >&2; die "no valid signature from the trusted identity"; }
echo "ok: signature verified for ${DIGEST}"

step "2/4 SBOM attestation"
cosign verify-attestation --type spdxjson "${COSIGN_ID[@]}" "${REF}" \
  > "${WORK}/sbom.att" 2>"${WORK}/sbom.err" \
  || { cat "${WORK}/sbom.err" >&2; die "no valid signed SBOM attestation"; }
# Each line is a DSSE envelope; the payload is a base64 in-toto statement.
head -n1 "${WORK}/sbom.att" | jq -r '.payload' | base64 -d | jq '.predicate' > "${WORK}/sbom.spdx.json"
pkgs="$(jq '.packages | length' "${WORK}/sbom.spdx.json")"
[ "${pkgs}" -gt 0 ] || die "SBOM attestation contains no packages"
echo "ok: SBOM attestation verified (${pkgs} packages)"

step "3/4 SLSA provenance"
if [ "${MODE}" = "keyless" ]; then
  # slsa-verifier checks the signature AND that the builder is the trusted SLSA
  # generator AND that the source repo/tag match what we expect to be released.
  slsa-verifier verify-image "${REF}" \
    --source-uri "github.com/${GITHUB_REPO}" \
    --source-tag "${RELEASE_TAG}" \
    || die "SLSA provenance did not verify (wrong builder, repo, or tag?)"
else
  cosign verify-attestation --type slsaprovenance "${COSIGN_ID[@]}" "${REF}" \
    > "${WORK}/prov.att" 2>"${WORK}/prov.err" \
    || { cat "${WORK}/prov.err" >&2; die "no valid signed provenance attestation"; }
  head -n1 "${WORK}/prov.att" | jq -r '.payload' | base64 -d > "${WORK}/prov.statement.json"
  # The statement's subject must be THIS digest, or the provenance describes some other artifact.
  want="${DIGEST#sha256:}"
  jq -e --arg d "${want}" '.subject[] | select(.digest.sha256 == $d)' "${WORK}/prov.statement.json" >/dev/null \
    || die "provenance subject does not match image digest"
  src="$(jq -r '.predicate.invocation.configSource.uri' "${WORK}/prov.statement.json")"
  echo "ok: provenance verified; source=${src}"
  echo "note: lab provenance is SELF-ATTESTED, not genuine SLSA (no isolated builder)"
fi

step "4/4 vulnerability gate on the attested SBOM (fail on >= ${GRYPE_FAIL_ON})"
grype "sbom:${WORK}/sbom.spdx.json" --fail-on "${GRYPE_FAIL_ON}" -q \
  || die "vulnerabilities at or above ${GRYPE_FAIL_ON} found"

printf '\nVERIFIED: %s\n' "${REF}"
