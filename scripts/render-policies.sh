#!/usr/bin/env bash
# Renders policy templates into policy/rendered/ (git-ignored).
#   lab:  injects the lab public key
#   prod: needs GITHUB_REPO=owner/repo (and optionally REGISTRY, default ghcr.io)
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

OUT="${ROOT}/policy/rendered"
mkdir -p "${OUT}"
TARGET="${1:-lab}"

case "${TARGET}" in
  lab)
    [ -f "${PUB}" ] || die "no lab public key at ${PUB}; run: make build-sign"
    # Indent the PEM block to sit under `data: |` (10 spaces).
    tmp_key="$(mktemp)"; trap 'rm -f "${tmp_key}"' EXIT
    sed 's/^/            /' "${PUB}" > "${tmp_key}"
    sed -e "/^__PUBLIC_KEY__\$/{r ${tmp_key}" -e 'd;}' \
      "${ROOT}/policy/lab/verify-images.yaml.tmpl" > "${OUT}/lab-verify-images.yaml"
    log "Rendered ${OUT}/lab-verify-images.yaml"
    ;;
  prod)
    : "${GITHUB_REPO:?set GITHUB_REPO=owner/repo}"
    [[ "${GITHUB_REPO}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "GITHUB_REPO must look like owner/repo"
    REGISTRY="${REGISTRY:-ghcr.io}"
    repo_lc="$(printf '%s' "${GITHUB_REPO}" | tr '[:upper:]' '[:lower:]')"
    repo_re="${GITHUB_REPO//./\\\\.}"     # escape dots for the regexp
    for f in "${ROOT}"/policy/prod/*.yaml.tmpl; do
      name="$(basename "${f}" .tmpl)"
      sed -e "s|__GITHUB_REPO__|${GITHUB_REPO}|g" \
          -e "s|__GITHUB_REPO_RE__|${repo_re}|g" \
          -e "s|__IMAGE_GLOB__|${REGISTRY}/${repo_lc}/inventory-api*|g" \
          -e "s|__IMAGE_PREFIX__|${REGISTRY}/${repo_lc}/inventory-api@sha256:|g" \
          "${f}" > "${OUT}/prod-${name}"
      log "Rendered ${OUT}/prod-${name}"
    done
    ;;
  *) die "usage: render-policies.sh [lab|prod]" ;;
esac
