#!/usr/bin/env bash
# session-sync.sh — keep the session's own clone and its active repo fast-forwarded DURING the session (T20261222-179589).
#
#   session-sync.sh hook                     UserPromptSubmit hook (async, hooks/hooks.json): fires for a typed prompt and for
#                                            a background job reporting back. Reads the hook JSON; prints only a lasting skip.
#   session-sync.sh start <dir> [<session>]  the SessionStart autosync (hooks/session-brief-hook.sh): the start folder only,
#                                            always fetches; prints the skip or failure line.
#   session-sync.sh merged                   end of /pr address's merge step, run from the clone whose PR merged: syncs the
#                                            session's clone or active repo when it is that repo; prints the result line.
#
# The only write to a clone is repo-sync.sh's `git merge --ff-only` under its rules. CCXP_AUTO_SYNC=0 turns all three off.
# Targets: the folder the session started in (CLAUDE_PROJECT_DIR, not the current folder) and its active repo; never a
# linked worktree; only a repo of this profile and GitHub account.
# Limits: one check per clone every CCXP_SYNC_INTERVAL seconds (default 180; `merged` skips this one), one at a time
# (lock), nothing when origin's default branch holds nothing new (`git ls-remote`), nothing while index.lock exists.
# A lasting skip is said once per session and reason. State: <profile>/state/repo-sync/ (CCXP_SYNC_STATE_DIR).
# Fails open: every mode exits 0. Bash 3.2 safe.

_SS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=repo-sync.sh
. "$_SS_HERE/repo-sync.sh"
# shellcheck source=../../_session/lock.sh
. "$_SS_HERE/../../_session/lock.sh"
# shellcheck source=../../_session/profile-dir.sh
. "$_SS_HERE/../../_session/profile-dir.sh"
# shellcheck source=../../_repos/active.sh
. "$_SS_HERE/../../_repos/active.sh"

SS_LOCK=""
SS_LINE=""

function ss-unlock() { [ -z "$SS_LOCK" ] || lock_release "$SS_LOCK"; SS_LOCK=""; }

# ss-state: the state folder, created; fails when there is no profile to keep it in
function ss-state() {
  local d="${CCXP_SYNC_STATE_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/state/repo-sync}}"
  [ -n "$d" ] && mkdir -p "$d" 2>/dev/null && printf '%s' "$d"
}

# ss-root <dir>: the top of the clone holding <dir>; fails for no repo and for a linked worktree
function ss-root() {
  local top
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
  top="$(CDPATH='' cd -P -- "$top" 2>/dev/null && pwd -P)" || return 1
  [ "$(git -C "$top" rev-parse --git-dir 2>/dev/null)" = "$(git -C "$top" rev-parse --git-common-dir 2>/dev/null)" ] || return 1
  printf '%s' "$top"
}

# ss-targets <start folder> [<session>]: the clones to keep up to date, one per line
function ss-targets() {
  local own="" act
  own="$(ss-root "$1")" && printf '%s\n' "$own"
  act="$(cd "$1" 2>/dev/null && CCXP_SESSION="${2:-${CCXP_SESSION:-}}" bash "$_SS_HERE/../../_repos/active.sh" resolve 2>/dev/null)" || return 0
  act="$(ss-root "$act")" || return 0
  [ "$act" = "$own" ] || printf '%s\n' "$act"
}

# ss-due <stamp file>: the last check is at least one window old (or missing, or from the future)
function ss-due() {
  local last="" now
  [ -r "$1" ] && read -r last < "$1"
  [[ "$last" =~ ^[0-9]+$ ]] || return 0
  now="$(date +%s)"
  [ $((now - last)) -ge "${CCXP_SYNC_INTERVAL:-180}" ] || [ "$now" -lt "$last" ]
}

# ss-moved <repo> <scratch file>: origin's default branch holds commits HEAD lacks. An unreadable origin reads as not moved.
function ss-moved() {
  local repo="$1" out="$2" sha=""
  rs-bounded "${CCXP_SYNC_FETCH_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 \
    git -C "$repo" ls-remote origin "refs/heads/$(rs-default "$repo")" </dev/null >"$out" 2>/dev/null || return 1
  read -r sha _ < "$out" || return 1
  [ -n "$sha" ] && ! git -C "$repo" merge-base --is-ancestor "$sha" HEAD 2>/dev/null
}

# ss-reason <result line>: the name of a LASTING reason; fails for a passing one (busy, fetch failed) and for a success
function ss-reason() {
  local b
  case "$1" in
    "skipped: modified or staged"*) echo dirty ;;
    "skipped: on branch "*) b="${1#skipped: on branch }"; echo "branch:${b%%,*}" ;;
    "skipped: detached"*) echo detached ;;
    "skipped: diverged"*) echo diverged ;;
    "skipped: a merge, rebase"*) echo operation ;;
    "skipped: untracked or ignored"*) echo overwrite ;;
    "failed: fast-forward refused") echo refused ;;
    *) return 1 ;;
  esac
}

# ss-first <said file> <session> <reason>: 0 the first time, and records it (the file keeps the last 100 entries)
function ss-first() {
  [ -n "$2" ] || return 0
  ! grep -qxF -- "$2 $3" "$1" 2>/dev/null || return 1
  { tail -n 99 "$1" 2>/dev/null; printf '%s %s\n' "$2" "$3"; } > "$1.new" && mv -f "$1.new" "$1"
  return 0
}

# ss-one <repo> <state|''> <mode: hook|start|merged> <session>: sets SS_LINE to the line to show, or empty
function ss-one() {
  local repo="$1" state="$2" mode="$3" sid="$4" key="" line reason
  SS_LINE=""
  if [ -n "$state" ]; then
    key="$state/$(printf '%s' "$repo" | cksum | awk '{print $1}')"
    [ "$mode" != hook ] || ss-due "$key.last" || return 0
    if [ "$mode" = merged ]; then
      # a run that checked origin before this merge landed may hold it: wait for it (about 30 s)
      lock_acquire "$key.lock" 600 60 0.5 || { echo 0 > "$key.last"; return 0; }
    elif ! lock_try "$key.lock"; then
      lock_break_stale "$key.lock" 600   # a killed run's lock
      lock_try "$key.lock" || return 0
    fi
    SS_LOCK="$key.lock"
    [ "$mode" != hook ] || ss-due "$key.last" || { ss-unlock; return 0; }
  fi
  # a running git command: leave the window unused, so the next prompt tries again
  if rs-busy "$repo"; then
    [ "$mode" != merged ] || [ -z "$key" ] || echo 0 > "$key.last"
    ss-unlock; return 0
  fi
  [ -z "$key" ] || date +%s > "$key.last"
  if ! rs-gate "$repo" || { [ "$mode" != start ] && ! ss-moved "$repo" "$key.remote"; }; then ss-unlock; return 0; fi
  line="$(rs-one "$repo")" || true
  case "$mode:$line" in
    *:"skipped: git is busy"*) [ -z "$key" ] || echo 0 > "$key.last" ;;   # try again at the next prompt
    merged:*) SS_LINE="$line" ;;
    start:skipped:*|start:failed:*)
      SS_LINE="$line"
      if [ -n "$key" ] && reason="$(ss-reason "$line")"; then ss-first "$key.said" "$sid" "$reason" || true; fi ;;
    hook:*)
      if [ -n "$key" ] && reason="$(ss-reason "$line")" && ss-first "$key.said" "$sid" "$reason"; then SS_LINE="$line"; fi ;;
  esac
  [ -z "$SS_LINE" ] || SS_LINE="$(basename "$repo"): $SS_LINE"
  ss-unlock
}

function ss-hook() {
  local json own sid state repo lines=""
  json="$(cat 2>/dev/null)" || json=""
  own="${CLAUDE_PROJECT_DIR:-$(jq -r '.cwd // empty' <<<"$json" 2>/dev/null)}"
  sid="$(jq -r '.session_id // empty' <<<"$json" 2>/dev/null)"
  # the account check resolves "this session" from the current folder: the start folder, whatever the session cd'd into
  [ -n "$own" ] && cd "$own" 2>/dev/null || return 0
  state="$(ss-state)" || return 0
  while IFS= read -r repo <&4; do
    ss-one "$repo" "$state" hook "${sid:-unknown}"
    [ -z "$SS_LINE" ] || lines="${lines:+$lines$'\n'}Repo sync (CCXP_AUTO_SYNC=0 turns it off): $SS_LINE"
  done 4< <(ss-targets "$own" "$sid")
  [ -z "$lines" ] || jq -cn --arg c "$lines" '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $c}}'
}

function ss-start() {
  local own="$1" sid="${2:-}" repo
  cd "$own" 2>/dev/null || return 0
  repo="$(ss-root "$own")" || return 0
  ss-one "$repo" "$(ss-state)" start "$sid"
  [ -z "$SS_LINE" ] || printf '%s\n' "$SS_LINE"
}

# ss-same-repo <clone> <clone>: both have the same origin
function ss-same-repo() {
  local a b
  a="$(git -C "$1" remote get-url origin 2>/dev/null)" || return 1
  b="$(git -C "$2" remote get-url origin 2>/dev/null)" || return 1
  a="${a%/}"; b="${b%/}"
  [ "${a%.git}" = "${b%.git}" ] || active-same-origin "$(active-origin-slug "$1")" "$(active-origin-slug "$2")"
}

function ss-merged() {
  local here own repo state
  here="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  # the session's start folder from its own registry record (--cwd /: never "the only session on this repo")
  own="${CLAUDE_PROJECT_DIR:-$(bash "$_SS_HERE/../../_session/session.sh" whoami --field cwd --cwd / 2>/dev/null)}"
  [ -n "$own" ] && cd "$own" 2>/dev/null || return 0
  state="$(ss-state)" || return 0
  # a job switches the session's active repo off for its own work (job-prompt.md); here that repo is the target
  unset CCXP_NO_ACTIVE DRIVE_NO_ACTIVE
  while IFS= read -r repo <&4; do
    ss-same-repo "$here" "$repo" || continue
    ss-one "$repo" "$state" merged ""
    [ -z "$SS_LINE" ] || printf '%s\n' "$SS_LINE"
  done 4< <(ss-targets "$own")
}

function session-sync-main() {
  [ "${CCXP_AUTO_SYNC:-}" != 0 ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  trap ss-unlock EXIT
  trap 'exit 143' INT TERM HUP
  case "${1:-}" in
    hook) ss-hook ;;
    start) ss-start "${2:-$PWD}" "${3:-}" ;;
    merged) ss-merged ;;
    *) echo "usage: session-sync.sh hook | start <dir> [<session>] | merged" >&2; return 2 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -uo pipefail
  session-sync-main "$@"
  exit $?
fi
