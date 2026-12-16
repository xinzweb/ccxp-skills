#!/usr/bin/env bash
# release-claim-pr.sh <task-id> [--no-branch] [--no-commit] [--message <msg>]
# /drive end-of-cycle claim release (T20261215-145872, design in T20261215-188784): the inverse of claim-pr.sh.
# A cycle that ends NEEDS-ATTENTION, STUCK or WAITING after it claimed must not leave the claim behind, so no
# claim outlives its work. Run it from a fresh main, then push and drive the one-file PR through /address-pr
# (a pure status change merges on the status-change tier).
#
#   1. read the claim: the task must be held by THIS clone; another session's claim (live or stale) is never
#      touched (exit 4); an unclaimed task has nothing to release (`none:<id>`, exit 0)
#   2. work in flight keeps the claim (exit 10): an open PR whose head branch is t<digits> or t<digits>-*, or a
#      pushed branch t<digits> or t<digits>-* (the exact `t<digits>-claim` and `t<digits>-release` branches do not count) whose last commit
#      is younger than RELEASE_INFLIGHT_HOURS (default 24). A stale unmerged branch does not hold a claim (the
#      staleness reclaim covers it). A fact that cannot be read (gh failed, ls-remote failed, fetch failed) keeps
#      the claim: a release is never made on a guess.
#   3. branch t<digits>-release off HEAD (skipped with --no-branch or when already on it; a leftover local branch
#      of that name from an earlier cycle is reset to HEAD, it only ever holds this status flip)
#      A cross-repo task (work in a target repo) is not visible here: /drive checks it first with
#      cross-repo-guard.sh and releases only on `none`.
#   4. task_claim.sh release <id> <status>: claimed_by, claimed_role, claimed_session and the takeover record
#      are cleared; status `In Progress` goes back to `Open`, every other status is kept (Design, Review, a
#      `Blocked by` wait, terminal ones), the same mapping `release-others` uses, so a design PR that merged is
#      never undone
#   5. commit ONLY that task file (path-scoped); --no-commit stops before this
# Never pushes, never opens a PR, never takes or forces a claim of another session.
#
# stdout: `released:<id> status=<final>` | `none:<id>` | `kept:<id> <reason>`.
# Exit: 0 released or nothing to release | 2 usage | 3 not a git repository / no task file in dev/TODO |
#       4 a step failed or the claim is another session's | 10 claim kept, work in flight.
#
# Env (tests): GH_SH, GIT_SH override the _gh wrappers; TASK_CLAIM_SH the claim script;
#              RELEASE_INFLIGHT_HOURS the age bound; RELEASE_NOW the clock (epoch seconds).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"
GIT_SH="${GIT_SH:-$HERE/../../_gh/git.sh}"

usage() { echo "usage: release-claim-pr.sh <task-id> [--no-branch] [--no-commit] [--message <msg>]" >&2; exit 2; }

# _claim_state <id>: mine | unclaimed | other:<claimant>, read in a subshell from task_claim.sh's functions
function _claim_state() {
  local id="$1" root="$2" line by mine
  (
    export TASK_CLAIM_DIR="$root/dev/TODO" TASK_CLAIM_NO_WARN=1
    # shellcheck source=../../_session/task_claim.sh
    source "${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"
    line="$(_tc_read "$id" 2>/dev/null)" || { echo unclaimed; exit 0; }
    by="${line#*$'\t'}"; [ "$by" != "$line" ] || by=""
    mine="$(_tc_claimant_id 2>/dev/null || true)"
    case "$(_tc_decide "$by" "$mine")" in
      none) echo unclaimed ;;
      mine) echo mine ;;
      *) echo "other:$by" ;;
    esac
  )
}

# _in_flight <digits>: prints the reason and returns 0 when work is in flight, 1 when none, 2 when unreadable
function _in_flight() {
  local digits="$1" hours="${RELEASE_INFLIGHT_HOURS:-24}" now="${RELEASE_NOW:-$(date +%s)}"
  local prs b ts names
  [[ "$hours" =~ ^[0-9]+$ ]] || hours=24
  prs="$(bash "$GH_SH" pr list --state open --limit 200 --json number,headRefName 2>/dev/null)" || return 2
  printf '%s' "$prs" | jq -e 'type == "array"' >/dev/null 2>&1 || return 2
  b="$(printf '%s' "$prs" | jq -r --arg d "t$digits" \
    '[.[] | select(.headRefName == $d or (.headRefName | startswith($d + "-")))
          | select(.headRefName != ($d + "-claim") and .headRefName != ($d + "-release"))] | sort_by(.number)
     | if length == 0 then empty else "#\(.[0].number) (\(.[0].headRefName))" end')"
  if [ -n "$b" ]; then echo "open PR $b"; return 0; fi

  git remote get-url origin >/dev/null 2>&1 || return 1   # no remote: no pushed branch to find
  names="$(GIT_TERMINAL_PROMPT=0 bash "$GIT_SH" ls-remote --heads origin "t${digits}-*" "t${digits}" 2>/dev/null \
    | awk -v c="t${digits}-claim" -v r="t${digits}-release" '{n=$2; sub("^refs/heads/","",n); if (n != c && n != r) print n}' | sort)" || return 2
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    GIT_TERMINAL_PROMPT=0 bash "$GIT_SH" fetch -q origin "$b" >/dev/null 2>&1 || return 2
    ts="$(git log -1 --format=%ct FETCH_HEAD 2>/dev/null)" || return 2
    [[ "$ts" =~ ^[0-9]+$ ]] || return 2
    if [ $(( now - ts )) -lt $(( hours * 3600 )) ]; then echo "pushed branch $b under ${hours}h old"; return 0; fi
  done <<< "$names"
  return 1
}

function release-claim-pr() {
  local id="" nobranch=0 nocommit=0 msg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-branch) nobranch=1; shift ;;
      --no-commit) nocommit=1; shift ;;
      --message) [ $# -ge 2 ] || usage; msg="$2"; shift 2 ;;
      -*) usage ;;
      *) [ -z "$id" ] || usage; id="$1"; shift ;;
    esac
  done
  [ -n "$id" ] || usage
  [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || { echo "release-claim-pr.sh: not a task id: $id" >&2; return 2; }

  local root claim file state pre final digits br cur why rc
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "release-claim-pr.sh: not a git repository" >&2; return 3; }
  cd "$root" || return 3
  claim="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"
  digits="${id#T}"

  pre="$(bash "$claim" read "$id" 2>/dev/null | cut -f1)"
  [ -n "$pre" ] || { echo "release-claim-pr.sh: no task file for $id" >&2; return 3; }   # before any branch or edit

  state="$(_claim_state "$id" "$root")"
  case "$state" in
    unclaimed) echo "none:$id"; return 0 ;;
    mine) ;;
    *) echo "release-claim-pr.sh: $id is claimed by another session (${state#other:}); not touched" >&2; return 4 ;;
  esac

  why="$(_in_flight "$digits")"; rc=$?
  case "$rc" in
    0) echo "kept:$id $why"; return 10 ;;
    1) ;;
    *) echo "kept:$id work in flight could not be read"; return 10 ;;
  esac

  if [ "$nobranch" -eq 0 ]; then
    br="t${digits}-release"
    cur="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
    if [ "$cur" != "$br" ]; then
      git checkout -q -B "$br" || { echo "release-claim-pr.sh: cannot create branch $br" >&2; return 4; }
    fi
  fi

  final="$pre"; [ "$pre" != "In Progress" ] || final="Open"
  bash "$claim" release "$id" "$final" >/dev/null || { echo "release-claim-pr.sh: release failed for $id" >&2; return 4; }
  bash "$HERE/../../_session/status.sh" "$id" "$final" >/dev/null 2>&1 || true   # board mirror, best-effort

  if [ "$nocommit" -eq 0 ]; then
    file="$(ls dev/TODO/"$id"-*.md dev/TODO/"$id".md 2>/dev/null | head -1)"
    [ -n "$file" ] || { echo "release-claim-pr.sh: task file vanished for $id" >&2; return 4; }
    [ -n "$msg" ] || msg="chore(todo): release claim $id"
    git add -- "$file"
    git commit -q -m "$msg" -- "$file" || { echo "release-claim-pr.sh: commit failed (nothing to commit?)" >&2; return 4; }
  fi
  echo "released:$id status=$final"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  release-claim-pr "$@"
  exit $?
fi
