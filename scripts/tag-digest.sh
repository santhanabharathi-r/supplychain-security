#!/usr/bin/env bash
# Adds a tag to the manifest at IMAGE@DIGEST WITHOUT changing it.
#
# Why not `docker buildx imagetools create --tag`? It wraps the image in a new
# image index. The tag then resolves to a digest that was never signed or
# verified. This script copies the exact manifest bytes under the new tag and
# fails unless the tag resolves to exactly DIGEST.
#
# Required env:
#   IMAGE   registry/path, no tag or digest, e.g. ghcr.io/owner/repo/inventory-api
#   DIGEST  sha256:<64 hex>
#   TAG     tag to add, e.g. v0.1.2
# Optional env:
#   REGISTRY_USER, REGISTRY_PASSWORD   credentials (bearer-token flow, as GHCR uses)
#   CURL_CA_BUNDLE                     CA file for a registry with a private CA (lab)
set -euo pipefail

die() { printf 'TAG FAILED: %s\n' "$*" >&2; exit 1; }

: "${IMAGE:?IMAGE is required}"
: "${DIGEST:?DIGEST is required}"
: "${TAG:?TAG is required}"
[[ "${DIGEST}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "DIGEST must be sha256:<64 hex>, got '${DIGEST}'"
[[ "${TAG}" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$ ]] || die "invalid tag '${TAG}'"
for t in curl jq; do command -v "$t" >/dev/null 2>&1 || die "required tool not installed: $t"; done

host="${IMAGE%%/*}"
repo="${IMAGE#*/}"
base="https://${host}/v2/${repo}"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT

sha256_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

auth=()
if [ -n "${REGISTRY_USER:-}" ]; then
  : "${REGISTRY_PASSWORD:?REGISTRY_PASSWORD is required with REGISTRY_USER}"
  token="$(curl -fsS -u "${REGISTRY_USER}:${REGISTRY_PASSWORD}" \
    "https://${host}/token?service=${host}&scope=repository:${repo}:pull,push" | jq -r '.token // empty')" \
    || die "could not get a registry token"
  [ -n "${token}" ] || die "registry returned no token"
  auth=(-H "Authorization: Bearer ${token}")
fi

ACCEPT='application/vnd.oci.image.manifest.v1+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.docker.distribution.manifest.list.v2+json'

# 1. Read the manifest by digest and prove the bytes match the digest.
curl -fsS ${auth[@]+"${auth[@]}"} -H "Accept: ${ACCEPT}" -D "${WORK}/h" -o "${WORK}/manifest" \
  "${base}/manifests/${DIGEST}" || die "cannot read ${IMAGE}@${DIGEST}"
[ "sha256:$(sha256_of "${WORK}/manifest")" = "${DIGEST}" ] || die "manifest bytes do not hash to ${DIGEST}"
ctype="$(grep -i '^content-type:' "${WORK}/h" | tail -n1 | cut -d' ' -f2- | tr -d '\r\n')"
[ -n "${ctype}" ] || die "registry gave no content type"

# 2. Write the same bytes under the tag.
curl -fsS ${auth[@]+"${auth[@]}"} -X PUT -H "Content-Type: ${ctype}" --data-binary "@${WORK}/manifest" \
  -o /dev/null "${base}/manifests/${TAG}" || die "cannot write tag ${TAG}"

# 3. The tag must now resolve to exactly the verified digest.
got="$(curl -fsSI ${auth[@]+"${auth[@]}"} -H "Accept: ${ACCEPT}" "${base}/manifests/${TAG}" \
  | grep -i '^docker-content-digest:' | tail -n1 | cut -d' ' -f2 | tr -d '\r\n')"
[ "${got}" = "${DIGEST}" ] || die "tag ${TAG} resolves to '${got}', expected ${DIGEST}"

printf 'TAGGED: %s:%s -> %s\n' "${IMAGE}" "${TAG}" "${DIGEST}"
