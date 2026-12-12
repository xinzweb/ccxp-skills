#!/usr/bin/env bash
# biz-review.sh: read-only helpers for /biz-review (config, queue-health, email-query, email-flag, assemble).
# Usage: biz-review.sh <config|queue-health|email-query|email-flag|assemble> [args]; see biz_review.py.
set -euo pipefail

function biz-review() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  python3 "$here/biz_review.py" "$@"
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  biz-review "$@"
fi
