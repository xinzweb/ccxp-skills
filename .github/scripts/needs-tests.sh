#!/usr/bin/env bash
# .github/scripts/needs-tests.sh — must the heavy test jobs run? (T20261226-408699)
#
# Usage: needs-tests.sh <event> [<before-sha>]   prints `run=true` or `run=false` (for $GITHUB_OUTPUT)
#   pull_request   the checkout is the PR's merge commit: HEAD^1..HEAD is what the PR changes
#   push           <before-sha>..HEAD
#   anything else  run
#
# run=false only when every changed file is on the ignore list below. A path not on the list,
# an empty change list or a failed look means run=true.
set -euo pipefail

# Task notes and plain docs that no test reads. Keep it short: a path not listed here runs everything.
function is-ignored() {
  case "$1" in
    dev/TODO/*|dev/JOURNAL/*|dev/PARKING/*|dev/EPICS/*|dev/ROADMAP.md|LICENSE) return 0 ;;
    *) return 1 ;;
  esac
}

function changed-files() {
  local event="${1:-}" base=""
  case "$event" in
    pull_request)
      git rev-parse -q --verify 'HEAD^2' >/dev/null || return 1   # not a merge commit: HEAD^1 would be one commit, not the PR
      base='HEAD^1' ;;
    push) base="${2:-}" ;;
    *) return 1 ;;
  esac
  [[ -n "$base" ]] || return 1
  # --no-renames: code moved into an ignored folder must still list the path it left.
  git -c core.quotePath=false diff --name-only --no-renames "$base" HEAD --
}

function needs-tests() {
  local files file
  if ! files="$(changed-files "$@")" || [[ -z "$files" ]]; then
    echo "needs-tests: no list of changed files: run everything" >&2
    echo "run=true"; return
  fi
  while IFS= read -r file; do
    if ! is-ignored "$file"; then
      echo "needs-tests: $file is not on the ignore list: run everything" >&2
      echo "run=true"; return
    fi
  done <<<"$files"
  echo "needs-tests: only task notes and plain docs changed" >&2
  echo "run=false"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  needs-tests "$@"
fi
