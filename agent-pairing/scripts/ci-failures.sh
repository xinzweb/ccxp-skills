#!/usr/bin/env bash
# ci-failures.sh plan [--default-branch <b>] [--todo-dir <dir>] | prompt <run-id> [workflow] [url] | record <run-id>
#
# Mechanics of the ccxp-agent "CI failure response" (agent-pairing/ci-failure.md, T20261124-395783, d148).
# Read-only except `record`; no network (the caller runs the one `gh run list` and pipes it in).
#
#   plan     stdin: the JSON array of `gh run list --status failure --json databaseId,workflowName,event,
#            headBranch,createdAt,url`. Keeps default-branch runs, `schedule` runs, `release` events and tag
#            pushes (headBranch like v1.2.3 or 1.2); drops PR-branch runs. Drops runs already handled: the run id
#            is in the marker file, a context file, the ledger, or an open task file; or a context file carries
#            both the workflow name and the run's date. Prints, oldest first, "dispatch<TAB>id<TAB>workflow<TAB>url"
#            (at most the ci-job-cap.sh number) and "next<TAB>id<TAB>workflow<TAB>url" for the rest. Exit 0.
#   prompt   print the job prompt for one run (the owner's rule, the steps, the stops). Exit 0.
#   record   append the run id to the marker file once dispatched (never re-dispatch a run id). Exit 0.
#
# Marker: ${CCXP_CI_MARKER:-<profile dir>/ccxp-ci-handled.txt}. Context dir: ${CCXP_CONTEXT_DIR:-<profile dir>/ccxp-context}.
# Ledger: ${CCXP_LEDGER_FILE:-<profile dir>/ccxp-ledger.json}. Default branch: --default-branch or CCXP_DEFAULT_BRANCH, else main.
set -euo pipefail

CF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -r "$CF_DIR/../../_session/profile-dir.sh" ] && . "$CF_DIR/../../_session/profile-dir.sh"

function cf-profile() { echo "${CCXP_PROFILE_DIR:?no profile dir; set CCXP_CI_MARKER, CCXP_CONTEXT_DIR and CCXP_LEDGER_FILE}"; }
function cf-marker() { echo "${CCXP_CI_MARKER:-$(cf-profile)/ccxp-ci-handled.txt}"; }
function cf-ctx() { echo "${CCXP_CONTEXT_DIR:-$(cf-profile)/ccxp-context}"; }
function cf-ledger() { echo "${CCXP_LEDGER_FILE:-$(cf-profile)/ccxp-ledger.json}"; }

# handled <id> <workflow> <date> <todo-dir>: exit 0 when already handled
function cf-handled() {
  local id="$1" wf="$2" day="$3" todo="$4" m ctx led
  m="$(cf-marker)"; ctx="$(cf-ctx)"; led="$(cf-ledger)"
  [ -r "$m" ] && grep -qxF "$id" "$m" && return 0
  [ -d "$ctx" ] && grep -rqwF -- "$id" "$ctx" 2>/dev/null && return 0
  [ -r "$led" ] && grep -qwF -- "$id" "$led" 2>/dev/null && return 0
  [ -n "$todo" ] && [ -d "$todo" ] && grep -rqwF -- "$id" "$todo" 2>/dev/null && return 0
  if [ -d "$ctx" ] && [ "$wf" != "-" ] && [ "$day" != "-" ]; then
    local f
    for f in "$ctx"/*; do
      [ -f "$f" ] || continue
      grep -F -- "$day" "$f" | grep -qwF -- "$wf" && return 0
    done
  fi
  return 1
}

function cf-plan() {
  local branch="${CCXP_DEFAULT_BRANCH:-main}" todo="" cap n=0 id wf url day
  while [ $# -gt 0 ]; do
    case "$1" in
      --default-branch) branch="${2:?}"; shift 2 ;;
      --todo-dir) todo="${2:?}"; shift 2 ;;
      *) echo "ci-failures: unknown argument $1" >&2; return 2 ;;
    esac
  done
  cap="$(bash "$CF_DIR/ci-job-cap.sh")"
  jq -r --arg b "$branch" '
    (if type == "array" then . else [] end)
    | map(select(.event != "pull_request" and .event != "pull_request_target"
        and (.headBranch == $b or .event == "schedule" or .event == "release"
             or ((.headBranch // "") | test("^v?[0-9]+(\\.[0-9]+)+$"))))) 
    | sort_by(.createdAt)[]
    | [(.databaseId | tostring), (.workflowName // "-"), ((.createdAt // "")[0:10]), (.url // "-")] | map(if . == "" then "-" else . end) | @tsv' |
    while IFS=$'\t' read -r id wf day url; do
      cf-handled "$id" "$wf" "$day" "$todo" && continue
      if [ "$n" -lt "$cap" ]; then printf 'dispatch\t%s\t%s\t%s\n' "$id" "$wf" "$url"; else printf 'next\t%s\t%s\t%s\n' "$id" "$wf" "$url"; fi
      n=$((n + 1))
    done
}

function cf-prompt() {
  local id="${1:?run id}" wf="${2:-}" url="${3:-}"
  cat <<TXT
CI failure job for run ${id}${wf:+ (workflow ${wf})}${url:+ ${url}}. Put the run id ${id} in the job title and this context file.
Owner's standing rule: "if you detect the CI failure, ... immediately started investigation and create new task, top it, and drive it right away." Do not ask first.
1. Run /rca ${id}. If it classifies the failure infra-flaky and the re-run is green, that is the investigation: no new task.
2. Otherwise file a task with /new-task (title names the workflow and the root cause), /top it, then /drive it to completion (merge only through /address-pr, plain --rebase, never --admin).
3. If the run has an alert in #slack-automation-alerts, use /labrun-rca instead of a bare /rca (one path); the RCA is one reply in the thread with no secrets or customer names.
$(bash "$(dirname "${BASH_SOURCE[0]}")/job-gates.sh" --authz "owner's standing rule for CI-failure jobs: investigate, file and drive a task, merge only through /address-pr for PRs the owner's account authored")
Stops: never publish, promote, tag or release, and never re-run a release or publish workflow (only nightly-style test runs may be re-run). Expired credentials or owner-account needs: stop with NEEDS INPUT. Never use the autopilot dispatch clone. Do not use Workflow or ScheduleWakeup.
TXT
}

function cf-record() {
  local id="${1:?run id}" m
  [[ "$id" =~ ^[0-9]+$ ]] || { echo "ci-failures: run id must be numeric" >&2; return 2; }
  m="$(cf-marker)"
  mkdir -p "$(dirname "$m")"
  grep -qxF "$id" "$m" 2>/dev/null || echo "$id" >>"$m"
}

function ci-failures() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    plan) cf-plan "$@" ;;
    prompt) cf-prompt "$@" ;;
    record) cf-record "$@" ;;
    *) echo "usage: ci-failures.sh plan [--default-branch b] [--todo-dir d] | prompt <run-id> [workflow] [url] | record <run-id>" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ci-failures "$@"
fi
