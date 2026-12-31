#!/usr/bin/env bash
# wait-pr.sh <pr-number> — settle a PR: poll it (bounded), then RE-READ it and report one outcome.
# The wait never ends in silence: every call returns a distinct exit the caller acts on in the
# same turn. Read-only: it never merges, rebases, closes or edits anything.
#
# stdout (one line) and exit, checked in this order on each poll:
#    0  merged             PR is MERGED: continue to /pr address §3.4
#   12  closed             CLOSED without merging: stop and report
#   14  conflict           mergeStateStatus DIRTY: rebase (rebase-pr.sh), push, wait again
#   13  checks-failed      a check failed/cancelled/timed out: fix (§2.c), push, wait again
#   10  green-not-merged   checks green and the PR is mergeable: run merge.sh now
#   15  blocked-approval   checks green but approval is missing (REVIEW_REQUIRED, CHANGES_REQUESTED, BLOCKED)
#   16  behind             head is BEHIND the base branch: rebase, push, wait again
#   11  still-pending      checks still running when TRIES ran out: call again (bounded by the budget)
#   17  budget-exhausted   the total budget passed while still pending: stop with NEEDS INPUT/STUCK
#    4  unreadable         gh failed (or returned unusable JSON) on every poll; never read as green
#    2  usage
# Pending states (checks queued/running, mergeStateStatus UNKNOWN) keep polling; everything else
# returns at once.
#
# The total budget over repeated calls needs nothing from the caller: the first pending poll of a PR
# head stores its start time on disk (an exported variable is gone in the next tool call). A settled
# outcome, a new head, or no call for 30 minutes starts a new budget.
#
# Env: WAIT_PR_TRIES (default 15, >=1), WAIT_PR_INTERVAL seconds (default 10, >=0),
#      WAIT_PR_BUDGET seconds (default 3600, >=1) total over repeated calls,
#      WAIT_PR_DEADLINE epoch seconds (overrides the stored budget).
# Env (tests): GH_SH overrides the gh command (default gh); WAIT_PR_NOW overrides `date +%s`;
# WAIT_PR_STATE_DIR overrides where the budget is kept (default <profile>/state/wait-pr).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-gh}"
TRIES="${WAIT_PR_TRIES:-15}"
INTERVAL="${WAIT_PR_INTERVAL:-10}"
DEADLINE="${WAIT_PR_DEADLINE:-}"
BUDGET="${WAIT_PR_BUDGET:-3600}"
GAP=1800
[ ! -r "$HERE/../../_session/profile-dir.sh" ] || . "$HERE/../../_session/profile-dir.sh"

usage() { echo "usage: wait-pr.sh <pr-number>" >&2; exit 2; }
[ "$#" -eq 1 ] || usage
pr="$1"
[[ "$pr" =~ ^[0-9]+$ ]] || usage
[[ "$TRIES" =~ ^[0-9]+$ ]] && [ "$TRIES" -ge 1 ] || { echo "wait-pr.sh: WAIT_PR_TRIES must be an integer >= 1" >&2; exit 2; }
[[ "$INTERVAL" =~ ^[0-9]+$ ]] || { echo "wait-pr.sh: WAIT_PR_INTERVAL must be an integer >= 0" >&2; exit 2; }
[ -z "$DEADLINE" ] || [[ "$DEADLINE" =~ ^[0-9]+$ ]] || { echo "wait-pr.sh: WAIT_PR_DEADLINE must be epoch seconds" >&2; exit 2; }
[[ "$BUDGET" =~ ^[0-9]+$ ]] && [ "$BUDGET" -ge 1 ] || { echo "wait-pr.sh: WAIT_PR_BUDGET must be an integer >= 1" >&2; exit 2; }
explicit="$DEADLINE" warned=0

# One jq pass: PR JSON -> one word (merged|closed|conflict|failed|pending|green|behind|approval|unknown).
CLASSIFY='
  def bad:  ["FAILURE","TIMED_OUT","CANCELLED","ACTION_REQUIRED","STARTUP_FAILURE","STALE"];
  def badstate: ["FAILURE","ERROR"];
  def waiting: ["PENDING","EXPECTED"];
  (.statusCheckRollup // []) as $r
  | ($r | any(.[]; ((.conclusion // "") as $c | bad | index($c)) != null
                   or ((.state // "") as $s | badstate | index($s)) != null)) as $failed
  | ($r | any(.[]; ((.status // "COMPLETED") != "COMPLETED")
                   or ((.state // "") as $s | waiting | index($s)) != null)) as $pending
  | (.mergeStateStatus // "UNKNOWN") as $m
  | if   .state == "MERGED" then "merged"
    elif .state == "CLOSED" then "closed"
    elif .state != "OPEN"   then "unknown"
    elif $m == "DIRTY"      then "conflict"
    elif $failed            then "failed"
    elif $pending or $m == "UNKNOWN" then "pending"
    elif $m == "BEHIND"     then "behind"
    elif $m == "BLOCKED" or (.reviewDecision // "") == "REVIEW_REQUIRED" or (.reviewDecision // "") == "CHANGES_REQUESTED" then "approval"
    else "green" end'

now() { if [ -n "${WAIT_PR_NOW:-}" ]; then echo "$WAIT_PR_NOW"; else date +%s; fi; }

# budget-files <key> -> the places this PR head's budget may be kept, best first.
budget-files() {
  local name dir
  name="pr$pr-$(cksum <<<"$1" | awk '{print $1}')"
  dir="${WAIT_PR_STATE_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/state/wait-pr}}"
  [ -z "$dir" ] || printf '%s/%s\n' "$dir" "$name"
  printf '%s/ccxp-wait-pr-%s/%s\n' "${TMPDIR:-/tmp}" "$(id -u)" "$name"
}

# stored-deadline <key>: set DEADLINE to the stored start plus BUDGET, starting a wait if there is none.
stored-deadline() {
  local f at start last
  at="$(now)"
  while IFS= read -r f; do
    mkdir -p "${f%/*}" 2>/dev/null || continue
    start="" last=""
    [ ! -r "$f" ] || read -r start last < "$f" || true
    if ! [[ "$start" =~ ^[0-9]+$ && "$last" =~ ^[0-9]+$ ]] || [ $((at - last)) -gt "$GAP" ]; then start=$at; fi
    if { printf '%s %s\n' "$start" "$at" > "$f"; } 2>/dev/null; then DEADLINE=$((start + BUDGET)); return 0; fi
  done < <(budget-files "$1")
  [ "$warned" = 1 ] || echo "wait-pr.sh: cannot store the wait budget, so repeated calls are not bounded: set WAIT_PR_DEADLINE" >&2
  warned=1
}

# A settled outcome ends the wait: the next pending one gets a budget of its own.
forget-deadline() {
  local f
  while IFS= read -r f; do [ ! -f "$f" ] || rm -f "$f"; done < <(budget-files "$1")
}

read_ok=0 i=1
while [ "$i" -le "$TRIES" ]; do
  view="$("$GH_SH" pr view "$pr" --json state,mergeStateStatus,reviewDecision,statusCheckRollup,headRefOid,url 2>/dev/null)" || view=""
  out="$(jq -r "$CLASSIFY" <<<"$view" 2>/dev/null)" || out=""
  key="$(jq -r '"\(.url // "") \(.headRefOid // "")"' <<<"$view" 2>/dev/null)" || key=""
  [ "${key// /}" != "" ] || key="$PWD"
  case "$out" in merged|closed|conflict|failed|green|approval|behind) forget-deadline "$key" ;; esac
  case "$out" in
    merged)   echo "merged"; exit 0 ;;
    closed)   echo "closed"; exit 12 ;;
    conflict) echo "conflict"; exit 14 ;;
    failed)   echo "checks-failed"; exit 13 ;;
    green)    echo "green-not-merged"; exit 10 ;;
    approval) echo "blocked-approval"; exit 15 ;;
    behind)   echo "behind"; exit 16 ;;
    pending)  read_ok=1; [ -n "$explicit" ] || stored-deadline "$key" ;;
  esac
  if [ -n "$DEADLINE" ] && [ "$(now)" -ge "$DEADLINE" ] && [ "$read_ok" = 1 ]; then
    echo "budget-exhausted"; exit 17
  fi
  [ "$i" -lt "$TRIES" ] && sleep "$INTERVAL"
  i=$((i + 1))
done
if [ "$read_ok" = 1 ]; then echo "still-pending"; exit 11; fi
echo "wait-pr.sh: could not read the state of PR #$pr" >&2
exit 4
