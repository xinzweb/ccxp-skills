#!/usr/bin/env bash
# ci-failures.sh plan [--default-branch <b>] [--todo-dir <dir>] | prompt <run-id> [workflow] [url] | record <run-id>
#
# Mechanics of the ccxp-agent "CI failure response" (agent-pairing/ci-failure.md, T20261124-395783, d148).
# Read-only except `record`; no network (the caller runs the one `gh run list` and pipes it in).
#
#   plan     stdin: the JSON array of the `gh run list --json databaseId,workflowName,event,
#            headBranch,createdAt,url` listings of ci-failure.md (failure, timed_out, startup_failure). Keeps default-branch runs, `schedule` runs, `release` events and tag
#            pushes (headBranch like v1.2.3 or 1.2); drops PR-branch runs. Drops runs already handled: the run id
#            is in the marker file, a context file, the ledger, or an open task file; or a context file carries
#            both the workflow name and the run's date. Prints, oldest first, "dispatch<TAB>id<TAB>workflow<TAB>url"
#            (at most the ci-job-cap.sh number) and "next<TAB>id<TAB>workflow<TAB>url" for the rest. Exit 0.
#   prompt   print the job prompt for one run (the owner's rule, the steps, the stops). Exit 0.
#   record   append the run id to the marker file once dispatched (never re-dispatch a run id). Exit 0.
#
# Marker: ${CCXP_CI_MARKER:-<profile dir>/ccxp-ci-handled.txt}. Context dir: ${CCXP_CONTEXT_DIR:-<profile dir>/ccxp-context}.
# Ledger: ${CCXP_LEDGER_FILE:-<profile dir>/ccxp-ledger.json}; with per-session isolation on (<profile>/ccxp-sessions/.isolation) every slot ledger
# <profile>/ccxp-sessions/<label>/ledger.json counts too, so an id any session handled is handled. Default branch: --default-branch or CCXP_DEFAULT_BRANCH, else main.
set -euo pipefail

CF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -r "$CF_DIR/../../_session/profile-dir.sh" ] && . "$CF_DIR/../../_session/profile-dir.sh"

function cf-profile() { echo "${CCXP_PROFILE_DIR:?no profile dir; set CCXP_CI_MARKER, CCXP_CONTEXT_DIR and CCXP_LEDGER_FILE}"; }
function cf-marker() { echo "${CCXP_CI_MARKER:-$(cf-profile)/ccxp-ci-handled.txt}"; }
function cf-ctx() { echo "${CCXP_CONTEXT_DIR:-$(cf-profile)/ccxp-context}"; }
function cf-ledger() { echo "${CCXP_LEDGER_FILE:-$(cf-profile)/ccxp-ledger.json}"; }
# every ledger file to search: the one ledger, or (no override) the legacy file plus each session slot's ledger
function cf-ledgers() {
  local sd f
  cf-ledger
  [ -z "${CCXP_LEDGER_FILE:-}" ] || return 0
  sd="${CCXP_SESSIONS_DIR:-$(cf-profile)/ccxp-sessions}"
  for f in "$sd"/*/ledger.json; do [ -f "$f" ] && echo "$f"; done
  return 0
}

# handled <id> <workflow> <date> <todo-dir>: exit 0 when already handled
function cf-handled() {
  local id="$1" wf="$2" day="$3" todo="$4" m ctx led
  m="$(cf-marker)"; ctx="$(cf-ctx)"
  [ -r "$m" ] && grep -qxF "$id" "$m" && return 0
  # /ci check only reports: its list of reported runs does not make a run handled
  [ -d "$ctx" ] && grep -rqwF --exclude=nightly-check-handled.txt -- "$id" "$ctx" 2>/dev/null && return 0
  while IFS= read -r led; do
    [ -r "$led" ] && grep -qwF -- "$id" "$led" 2>/dev/null && return 0
  done < <(cf-ledgers)
  [ -n "$todo" ] && [ -d "$todo" ] && grep -rqwF -- "$id" "$todo" 2>/dev/null && return 0
  if [ -d "$ctx" ] && [ "$wf" != "-" ] && [ "$day" != "-" ]; then
    local f
    for f in "$ctx"/*; do
      [ -f "$f" ] && [ "${f##*/}" != nightly-check-handled.txt ] || continue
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
    {
    while IFS=$'\t' read -r id wf day url; do
      cf-handled "$id" "$wf" "$day" "$todo" && continue
      if [ "$n" -lt "$cap" ]; then printf 'dispatch\t%s\t%s\t%s\n' "$id" "$wf" "$url"; else printf 'next\t%s\t%s\t%s\n' "$id" "$wf" "$url"; fi
      n=$((n + 1))
    done
    # Capped failures are never silent: the notice (stderr) tells the caller to name them under Next (T20261207-514966).
    [ "$n" -gt "$cap" ] && echo "ci-failures: $((n - cap)) failure(s) over the cap of $cap: not dispatched this turn, list them under Next so the owner sees them" >&2
    return 0
    }
}

# Per-run fix-PR cap (T20261207-514966): CCXP_CI_RUN_FIX_CAP, a positive integer, default 2.
function cf-run-fix-cap() { local v="${CCXP_CI_RUN_FIX_CAP:-}"; if [[ "$v" =~ ^[0-9]{1,3}$ ]] && ((10#$v > 0)); then echo $((10#$v)); else echo 2; fi; }

function cf-prompt() {
  local id="${1:?run id}" wf="${2:-}" url="${3:-}" fixcap
  fixcap="$(cf-run-fix-cap)"
  local gate
  gate="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/rca/scripts/rerun-gate.sh"
  cat <<TXT
CI failure job for run ${id}${wf:+ (workflow ${wf})}${url:+ ${url}}. Put the run id ${id} in the job title and this context file.
Owner's standing rule: "if you detect the CI failure, ... immediately started investigation and create new task, top it, and drive it right away." Do not ask first.
1. Run /rca ${id}. If it classifies the failure infra-flaky and the re-run is green, that is the investigation: no new task.
2. Otherwise file a task with /task new (title names the workflow and the root cause), /task queue <id> top it, then /drive it to completion (merge only through /pr address, plain --rebase, never --admin).
   Evidence line: before filing the task or opening any fix, quote the failing job, step and the first meaningful error from the run log (a few lines, with the commit SHA) in the task body; /rca's Evidence-required rule applies. If the log is gone or the cause cannot be proven, say Unconfirmed and file the instrumentation task /rca describes: the investigation and the task still start at once, the evidence line is never a reason to wait or to ask.
   Per-run cap: at most ${fixcap} fix PRs for run ${id}. After that stop with NEEDS INPUT, giving the PRs tried and the log lines each fix assumed, so the owner sees it.
   Verify (after the last fix PR merges): first judge the workflow, \`bash ${gate} file <workflow.yml>\` on the default branch's copy of its file (a checkout of origin/<default>); only \`rerun=ok\` (exit 0) lets you start it, any other answer: start nothing and stop with NEEDS INPUT naming the workflow and the reason to the owner. Then dispatch it once on the default branch with \`gh workflow run\` (same inputs as the failed run where readable), then poll for the result with a bounded wait (\`gh run watch\` or a capped \`gh run view\` loop, at most 30 minutes). A green manual run closes the task and is your report. A red run is one more RCA round, counted against the same cap of ${fixcap} fix PRs for run ${id}. Inputs not readable from the failed run, secrets or expired credentials needed, or a timeout: stop with NEEDS INPUT naming the run URL, never a guess and never an open-ended wait. Only nightly-style test workflows are dispatched, never a release or publish one (see Stops).
3. If the run has an alert in #slack-automation-alerts, use /ci alert instead of a bare /rca (one path); the RCA is one reply in the thread with no secrets or customer names. If the thread already has an RCA that filed no task (a /ci check report), run /rca ${id} and go on with step 2.
$(bash "$(dirname "${BASH_SOURCE[0]}")/job-gates.sh" --authz "owner's standing rule for CI-failure jobs: investigate, file and drive a task, merge only through /pr address for PRs the owner's account authored")
Stops: never publish, promote, tag or release, and never start a workflow again (\`gh workflow run\` or a re-run) that rerun-gate.sh did not answer \`rerun=ok\` for. Expired credentials or owner-account needs: stop with NEEDS INPUT. Never use the autopilot dispatch clone. Do not use Workflow or ScheduleWakeup.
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
