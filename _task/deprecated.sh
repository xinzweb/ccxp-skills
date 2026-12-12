#!/usr/bin/env bash
# _task/deprecated.sh — the single source of the old-task-skill deprecation notice.
#
#   deprecated.sh <old-name> <verb>
#
# Prints exactly one line, e.g. for `new-task new`:
#   /new-task is deprecated, use /task new instead; it will be removed in the next major release.
# Exit 0 on success, 2 on bad usage (nothing printed to stdout). Read-only, idempotent, sourceable.
set -euo pipefail

function task-deprecated-notice() {
  local old="${1:-}" verb="${2:-}"
  local valid='^[a-z][a-z-]*$'
  if [[ ! "$old" =~ $valid || ! "$verb" =~ $valid ]]; then
    echo "usage: deprecated.sh <old-name> <verb>   (lowercase words, no leading slash)" >&2
    return 2
  fi
  echo "/${old} is deprecated, use /task ${verb} instead; it will be removed in the next major release."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  task-deprecated-notice "$@"
fi
