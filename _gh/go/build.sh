#!/usr/bin/env bash
# _gh/go/build.sh — plain build of the ccxp-gh binary into _gh/bin/ccxp-gh
# (gitignored) or the given path; used by tests. To install for real
# (self-test, atomic move, gh/git links) use _gh/go/install.sh.
#
# Usage: bash _gh/go/build.sh [output-path]
set -euo pipefail

function build-ccxp-gh() {
  local here out
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  out="${1:-$here/../bin/ccxp-gh}"
  mkdir -p "$(dirname "$out")"
  (cd "$here" && go build -o "$out" .)
  printf '%s\n' "$out"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  build-ccxp-gh "$@"
fi
