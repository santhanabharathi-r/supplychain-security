#!/usr/bin/env bash
# Builds the four image variants the admission tests need.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
for v in good noprov wrongkey badsource unsigned; do
  "${ROOT}/scripts/build-sign.sh" "${v}"
done
log "Fixtures ready: $(cat "${LAB_DIR}"/*.digest | wc -l | tr -d ' ') images in ${REG_PUSH}"
