#!/usr/bin/env bash
# Compatibility wrapper: the distill pipeline moved to distill/scripts/persona-review.sh
# (/distill, T20261210-256452). Old callers of retro/scripts/persona-review.sh keep working.
set -euo pipefail
exec bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../distill/scripts/persona-review.sh" "$@"
