#!/usr/bin/env bash
# task-ready.sh <T-id> [--root <dir>] — the read-only readiness check shared by /drive (before it
# claims) and the autopilot scanner (before it dispatches). T20261215-142642, design in T20261215-188784.
#
# Writes nothing: no claim, no status flip, no branch, no PR, no agent. One task, one verdict.
#
# stdout, always three lines:
#   READY | NOT-READY
#   reason: <one line>
#   snapshot: <digest of the facts the verdict was read from>
# Exit: 0 READY | 1 NOT-READY | 2 usage | 3 no task file in <root>/dev/TODO (closed, parked or absent).
#
# Checks, in order, first failure wins; none failing is READY:
#   1 a live peer holds the claim                     (todo-claim-state: peer:*)
#   2 a typed or prose `Blocked by` wait             (todo-gated on the status line)
#   3 an external `depends_on` entry                 (todo-external): `pr:<n>` is met when that PR is
#       merged or closed, `run:<id>` when that run is completed; any other entry (human, person:<alias>,
#       ext:<text>, owner-decision, vpn, ...) blocks until the owner drops it from the task file
#   4 an open task-id dependency                     (names the first free leaf, todo-deps.sh leaf)
# A fact that cannot be read (no network, a gh failure) never blocks: the condition counts as met and the
# snapshot records `unread` (fail open; /drive's own first phase re-checks, as preflight.sh does for freeze).
# The one exception is another clone's claim whose liveness cannot be read: that counts as live (task_claim.sh
# `reclaimable` fails closed), so a claim is never taken on a guess.
# A malformed pr:/run: entry (`pr:#42`, `run:abc`) is not readable, so it waits for the owner like any other entry.
# Writes: nothing in the repo or the task files. Two side effects of the shared helpers are kept and accepted: the
# claimant identity files in the profile (created once on first use, as every claim read does), and whatever
# `_gh/git.sh` (ccxp-gh) sets in the repo-local git config for the one `ls-remote`.
# Deliberately NOT here: a foreign `target-repo` (an explicit /drive takes the cross-repo route, drive/SKILL.md
# Phase 1.5; only the scanner skips it) and anything that needs the design text read.
#
# snapshot = sha256 over: the task file minus the claim-written lines (claimed_by, claimed_role, claimed_session,
# claimed_takeover_from, scheduled: acquire stamps `scheduled` and release leaves it); each dependency id with
# open|gone; each pr:/run: state; whether a live peer holds a claim; the remote branches `t<digits>*` (name and
# head, `-claim` and `-release` ones left out so a claim followed by its release does not move it).
#
# The body runs in a subshell, so sourcing this file and calling `task-ready` leaves the caller's cwd, shell options
# and variables alone.
#
# Env (tests): GH_SH, GIT_SH override the _gh wrappers; TASK_READY_NO_NET=1 skips every network read (all unread).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"
GIT_SH="${GIT_SH:-$HERE/../../_gh/git.sh}"

usage() { echo "usage: task-ready.sh <T-id> [--root <dir>]" >&2; exit 2; }

function task-ready-sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -c1-16; else shasum -a 256 | cut -c1-16; fi
}

# _net <cmd...>: run a network read from the task repo; nothing printed and rc 1 when disabled or failed
function _net() {
  [ "${TASK_READY_NO_NET:-0}" = 1 ] && return 1
  ( cd "$ROOT" && "$@" ) 2>/dev/null
}

# task-ready-claim <id>: mine | peer:<claimant> | reclaimable:<claimant> | unclaimed, for the repo in the cwd.
# Same verdicts as todo-claim-state, read in a subshell from task_claim.sh's functions (sourcing it has no side
# effect) so the claimant cache is not written; an unreadable liveness reads as live (peer).
function task-ready-claim() {
  local id="$1"
  [ "${CCXP_PEER_MODE:-1}" = 0 ] && { echo unclaimed; return 0; }
  (
    export TASK_CLAIM_DIR="$ROOT/dev/TODO" TASK_CLAIM_NO_WARN=1
    # shellcheck source=../../_session/task_claim.sh
    source "$HERE/../../_session/task_claim.sh"
    line="$(_tc_read "$id" 2>/dev/null)" || { echo unclaimed; exit 0; }
    by="${line#*$'\t'}"; [ "$by" != "$line" ] || by=""
    mine="$(_tc_claimant_id 2>/dev/null || true)"
    case "$(_tc_decide "$by" "$mine")" in   # none (empty or `none`) | mine (also this clone's pre-6.2.1 id) | other
      none) echo unclaimed ;;
      mine) echo mine ;;
      *) if [ "$(_tc_reclaimable "$id" 2>/dev/null || true)" = reclaimable ]; then echo "reclaimable:$by"; else echo "peer:$by"; fi ;;
    esac
  )
}

function task-ready() (
  # the todo lib turns on errexit; it is sourced inside this subshell so a sourcing caller keeps its options
  # shellcheck source=../../task/scripts/_lib.sh
  source "$HERE/../../task/scripts/_lib.sh"
  local id="" root=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) [ $# -ge 2 ] || usage; root="$2"; shift 2 ;;
      -h|--help) usage ;;
      -*) usage ;;
      *) [ -z "$id" ] || usage; id="$1"; shift ;;
    esac
  done
  [ -n "$id" ] || usage
  [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || { echo "task-ready.sh: not a task id: $id" >&2; exit 2; }
  [ -n "$root" ] || root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  [ -d "$root" ] || { echo "task-ready.sh: not a directory: $root" >&2; exit 2; }
  ROOT="$(cd "$root" && pwd)"
  cd "$ROOT" || exit 2   # every claim, leaf and network read below is about this repo, not the caller's

  local file="" m rest
  for m in "$ROOT/dev/TODO/$id"-*.md "$ROOT/dev/TODO/$id.md"; do
    [ -e "$m" ] || continue
    rest="$(basename "$m")"; rest="${rest#"$id"}"; rest="${rest#-}"
    case "$rest" in [0-9]*) continue ;; esac   # T20000101 must not resolve to T20000101-000001-...
    file="$m"; break
  done
  [ -n "$file" ] || { echo "task-ready.sh: no task file for $id in $ROOT/dev/TODO" >&2; exit 3; }

  local verdict="" reason="" snap="" leaf="" dep state ext n
  local -a parts=()

  # --- facts (all read-only), folded into the snapshot -----------------------------------------
  parts+=("file:$(tr -d '\r' < "$file" | grep -vE '^(claimed_by|claimed_role|claimed_session|claimed_takeover_from|scheduled):' | task-ready-sha)")

  local claim=""
  claim="$(task-ready-claim "$id")"
  case "$claim" in peer:*) parts+=("peer:yes") ;; *) parts+=("peer:no") ;; esac

  # dependencies: a task id is open while its file is in dev/TODO
  local -a open_deps=()
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    if compgen -G "$ROOT/dev/TODO/$dep-*.md" >/dev/null || [ -e "$ROOT/dev/TODO/$dep.md" ]; then
      open_deps+=("$dep"); parts+=("dep:$dep:open")
    else
      parts+=("dep:$dep:gone")
    fi
  done < <(todo-deps "$file" 2>/dev/null || true)

  # external entries: pr:<n> and run:<id> are read, every other entry blocks
  local -a blocking_ext=()
  while IFS= read -r ext; do
    [ -n "$ext" ] || continue
    case "$ext" in
      pr:[0-9]*)
        n="${ext#pr:}"
        if [[ ! "$n" =~ ^[0-9]+$ ]]; then parts+=("ext:$ext:waits"); blocking_ext+=("$ext"); continue; fi
        state="$(_net bash "$GH_SH" pr view "$n" --json state --jq .state | head -1)" || state=unread
        [ -n "$state" ] || state=unread
        parts+=("ext:$ext:$state")
        [ "$state" = OPEN ] && blocking_ext+=("$ext (open)")
        ;;
      run:[0-9]*)
        n="${ext#run:}"
        if [[ ! "$n" =~ ^[0-9]+$ ]]; then parts+=("ext:$ext:waits"); blocking_ext+=("$ext"); continue; fi
        state="$(_net bash "$GH_SH" api "repos/{owner}/{repo}/actions/runs/$n" --jq .status | head -1)" || state=unread
        [ -n "$state" ] || state=unread
        parts+=("ext:$ext:$state")
        [ "$state" != unread ] && [ "$state" != completed ] && blocking_ext+=("$ext ($state)")
        ;;
      *) parts+=("ext:$ext:waits"); blocking_ext+=("$ext") ;;
    esac
  done < <(todo-external "$file" 2>/dev/null || true)

  # remote work branches t<digits>*, minus -claim and -release (a claim then its release leaves no trace)
  local digits="${id#T}" branches="" b
  branches="unread"
  if git remote get-url origin >/dev/null 2>&1; then
    branches="$(GIT_TERMINAL_PROMPT=0 _net bash "$GIT_SH" ls-remote --heads origin "t${digits}-*" "t${digits}" | awk '{n=$2; sub("^refs/heads/","",n); if (n !~ /-(claim|release)$/) print n" "substr($1,1,12)}' | sort)" || branches="unread"
  fi
  [ "${TASK_READY_NO_NET:-0}" = 1 ] && branches="unread"
  parts+=("branches:$(printf '%s' "$branches" | task-ready-sha)")
  snap="$(printf '%s\n' "${parts[@]}" | task-ready-sha)"

  # --- verdict, first failure wins ---------------------------------------------------------------
  local status_line; status_line="status: $(todo-fm-get "$file" status)"
  if [ "${claim%%:*}" = peer ]; then
    verdict=NOT-READY; reason="claimed by a live session (${claim#peer:})"
  elif todo-gated "$status_line"; then
    verdict=NOT-READY; reason="waits on a person or outside party (${status_line#status: })"
  elif [ "${#blocking_ext[@]}" -gt 0 ]; then
    verdict=NOT-READY; reason="waits on ${blocking_ext[0]}"
    [ "${#blocking_ext[@]}" -le 1 ] || reason="$reason (+$(( ${#blocking_ext[@]} - 1 )) more)"
  elif [ "${#open_deps[@]}" -gt 0 ]; then
    leaf="$(bash "$HERE/../../task/scripts/todo-deps.sh" leaf "$id" --dir "$ROOT/dev/TODO" 2>/dev/null || true)"
    verdict=NOT-READY; reason="depends on ${open_deps[0]}"
    [ "${#open_deps[@]}" -le 1 ] || reason="$reason (+$(( ${#open_deps[@]} - 1 )) more)"
    if [ -n "$leaf" ] && [ "$leaf" != "$id" ]; then reason="$reason, first free leaf $leaf"; else reason="$reason, no free leaf"; fi
  else
    verdict=READY
    case "$claim" in
      mine) reason="claimed by this clone" ;;
      reclaimable:*) reason="reclaimable stale claim (${claim#reclaimable:})" ;;
      *) reason=free ;;
    esac
    b="$(printf '%s\n' "$branches" | awk 'NF==2 {print $1; exit}')"
    [ -z "$b" ] || [ "$branches" = unread ] || reason="work in flight on branch $b"
  fi

  printf '%s\nreason: %s\nsnapshot: %s\n' "$verdict" "$reason" "$snap"
  [ "$verdict" = READY ]
)

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  task-ready "$@"
fi
