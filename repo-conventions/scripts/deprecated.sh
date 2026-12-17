#!/usr/bin/env bash
# deprecated.sh — the single source of the /repo-conventions deprecation notice.
#
#   deprecated.sh
#
# Prints exactly one line:
#   /repo-conventions moved to /repo conventions; this alias is deprecated and will be removed in the next major release.
# Exit 0. Read-only, idempotent, sourceable. Removed together with the alias skill (registry row
# `repo-conventions-alias` in dev/DEPRECATIONS.md).
set -euo pipefail

function repo-conventions-deprecated-notice() {
  echo "/repo-conventions moved to /repo conventions; this alias is deprecated and will be removed in the next major release."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  repo-conventions-deprecated-notice "$@"
fi
