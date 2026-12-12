#!/usr/bin/env bash
# pr-sync.sh <pr-number> <task-id>
# /address-pr §1.5: mirror the PR onto its task, best-effort. Status=Review, append the PR
# ref to the Project item title (set-pr-ref.sh, idempotent), and print the informational
# clone-locality note (a non-zero in-this-repo.sh is expected in a cross-repo target clone).
# An empty <task-id> (untracked branch) skips every write. Never fails the caller: every
# step's failure goes to stderr and the exit stays 0 (2 only for a usage error).
#
# stdout (one line): synced <task-id> | skipped: no task id
# Env (tests): STATUS_SH, SET_PR_REF_SH, IN_THIS_REPO_SH, GH_SH override the sibling scripts.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATUS_SH="${STATUS_SH:-$HERE/../../_session/status.sh}"
SET_PR_REF_SH="${SET_PR_REF_SH:-$HERE/../../_session/set-pr-ref.sh}"
IN_THIS_REPO_SH="${IN_THIS_REPO_SH:-$HERE/../../_taskid/in-this-repo.sh}"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"

pr_sync() {
  [ "$#" -eq 2 ] && [[ "$1" =~ ^[0-9]+$ ]] || { echo "usage: pr-sync.sh <pr-number> <task-id>" >&2; return 2; }
  local pr="$1" task="$2" url
  [ -n "$task" ] || { echo "skipped: no task id"; return 0; }
  bash "$STATUS_SH" "$task" Review || true
  url="$(bash "$GH_SH" pr view "$pr" --json url --jq .url 2>/dev/null)" || url=""
  [ -z "$url" ] || bash "$SET_PR_REF_SH" "$task" "$url" || true
  bash "$IN_THIS_REPO_SH" "$task" >&2 || true
  echo "synced $task"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  pr_sync "$@"
fi
