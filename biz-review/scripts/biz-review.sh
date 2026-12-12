#!/usr/bin/env bash
# biz-review.sh: read-only helpers for /biz-review (config, queue-health, email-query, email-flag, assemble).
# Usage: biz-review.sh <config|queue-health|email-query|email-flag|assemble> [args]; see biz_review.py.
set -euo pipefail

_BR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_session/profile-dir.sh
[ -r "$_BR_DIR/../../_session/profile-dir.sh" ] && . "$_BR_DIR/../../_session/profile-dir.sh"

function biz-review() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  CCXP_PROFILE_DIR="${CCXP_PROFILE_DIR:-}" python3 -I "$here/biz_review.py" "$@"
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  biz-review "$@"
fi
