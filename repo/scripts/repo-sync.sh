#!/usr/bin/env bash
# repo-sync.sh — `/repo sync` (T20261220-264787): fast-forward the owner's clones to origin's default branch.
#
#   repo-sync.sh [--all]                 every registered repo of this profile and GitHub account
#   repo-sync.sh <name>                  one registered repo (name, owner/name or alias, like `/repo switch`)
#   repo-sync.sh --path <dir> [--quiet]  one clone, no registry (the SessionStart hook); --quiet prints only skip/failure
#
# One output line per repo: `<name>: synced <old>..<new> (N commits)` | `current` | `skipped: <reason>` | `failed: <reason>`.
# A clone is fast-forwarded only when it is on its default branch with no modified or staged TRACKED file; untracked
# files do not block it, and one the merge would overwrite (ignored ones too) skips the clone. A clone whose index.lock
# exists (a git command is running) is skipped. It never stashes, resets, rebases, cleans, checks out another branch, forces, prunes, or deletes
# a branch, tag or worktree: the only writes are `git fetch --no-tags --no-prune origin` and `git merge --ff-only`.
# Repos of another CLAUDE_CONFIG_DIR or GitHub account are not touched (same gate as `/repo switch`).
# CCXP_SYNC_FETCH_TIMEOUT (seconds, default 20) bounds each fetch.
# Also called during the session by session-sync.sh (T20261222-179589), which sources it.
# Exit: 0 all lines synced/current/skipped, 1 at least one failed, 2 usage, 4 no match, 7 named repo of another profile/account.
# Sourceable (functions only); bash 3.2 safe.

# rs-default <repo>: default branch from the local origin/HEAD, else main, else master (no network)
function rs-default() {
  local b
  b="$(git -C "$1" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  b="${b#origin/}"
  if [ -z "$b" ]; then
    if git -C "$1" rev-parse -q --verify refs/remotes/origin/main >/dev/null 2>&1; then b=main; else b=master; fi
  fi
  printf '%s\n' "$b"
}

# rs-kill-tree <pid>: end a process and everything it started (git starts ssh or git-remote-https). The children are
# listed first (they move away once it dies) but killed after it: a shell that sees its child end first can leave with 0.
function rs-kill-tree() {
  local c kids
  kids="$(pgrep -P "$1" 2>/dev/null)" || true
  kill "$1" 2>/dev/null || true
  for c in $kids; do rs-kill-tree "$c"; done
}

# rs-bounded <seconds> <command...>: run it, ending it after <seconds>: `timeout`/`gtimeout`, else a shell watchdog (stock macOS has neither)
function rs-bounded() {
  local secs="$1" tool="" pid rc=0
  shift
  if command -v timeout >/dev/null 2>&1; then tool=timeout; elif command -v gtimeout >/dev/null 2>&1; then tool=gtimeout; fi
  if [ -n "$tool" ]; then "$tool" "$secs" "$@"; return; fi
  # `timeout` also takes 1.5 or 20s; this shell counts whole seconds, so anything else gets the default
  case "$secs" in ''|*[!0-9]*) secs=20 ;; esac
  secs=$((10#$secs))
  [ "$secs" -gt 0 ] || secs=20
  "$@" &
  pid=$!
  # the watchdog looks once a second and ends by itself soon after the command, so nothing has to signal it; it holds none
  # of the caller's pipes (3 is bats')
  (
    left="$secs"
    while [ "$left" -gt 0 ]; do
      sleep 1 || exit 0
      kill -0 "$pid" 2>/dev/null || exit 0
      left=$((left - 1))
    done
    rs-kill-tree "$pid"
  ) </dev/null >/dev/null 2>&1 3>&- &
  wait "$pid" || rc=$?
  return "$rc"
}

# rs-busy <repo>: 0 while the clone's index.lock exists (a running git command, or one that crashed)
function rs-busy() {
  local lock
  lock="$(git -C "$1" rev-parse --git-path index.lock 2>/dev/null)" || return 1
  case "$lock" in /*) ;; *) lock="$1/$lock" ;; esac
  [ -e "$lock" ]
}

# rs-operation <repo>: 0 while a merge, rebase, am, cherry-pick, revert or bisect is unfinished (the tree can be clean)
function rs-operation() {
  local m f
  for m in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-apply rebase-merge sequencer; do
    f="$(git -C "$1" rev-parse --git-path "$m" 2>/dev/null)" || continue
    case "$f" in /*) ;; *) f="$1/$f" ;; esac
    [ ! -e "$f" ] || return 0
  done
  return 1
}

# rs-ready <repo> <default branch>: why the clone must be left alone (return 3), nothing when it may be fast-forwarded
function rs-ready() {
  local cur
  cur="$(git -C "$1" branch --show-current 2>/dev/null || true)"
  [ -n "$cur" ] || { echo "skipped: detached HEAD, not on $2"; return 3; }
  [ "$cur" = "$2" ] || { echo "skipped: on branch $cur, not $2"; return 3; }
  ! rs-busy "$1" || { echo "skipped: git is busy (index.lock)"; return 3; }
  ! rs-operation "$1" || { echo "skipped: a merge, rebase, cherry-pick, revert or bisect is in progress"; return 3; }
  if [ -n "$(git -C "$1" --no-optional-locks status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    echo "skipped: modified or staged tracked files"; return 3
  fi
}

# rs-one <repo>: print one result line (without the name); return 0 synced/current/skipped (skip = 3), 1 failed
# Return codes: 0 synced or current, 3 skipped, 1 failed.
function rs-one() {
  local repo="$1" def old new err n ahead behind
  git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "failed: not a git work tree"; return 1; }
  git -C "$repo" remote get-url origin >/dev/null 2>&1 || { echo "skipped: no origin remote"; return 3; }
  def="$(rs-default "$repo")"
  rs-ready "$repo" "$def" || return 3
  if ! rs-bounded "${CCXP_SYNC_FETCH_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 \
      git -C "$repo" -c gc.auto=0 fetch --quiet --no-tags --no-prune --no-recurse-submodules origin </dev/null >/dev/null 2>&1; then
    echo "failed: fetch of origin failed"; return 1
  fi
  git -C "$repo" rev-parse -q --verify "refs/remotes/origin/$def" >/dev/null 2>&1 \
    || { echo "failed: origin/$def not found"; return 1; }
  old="$(git -C "$repo" rev-parse HEAD)"
  new="$(git -C "$repo" rev-parse "refs/remotes/origin/$def")"
  if [ "$old" = "$new" ] || git -C "$repo" merge-base --is-ancestor "$new" "$old" 2>/dev/null; then
    echo "current"; return 0
  fi
  if ! git -C "$repo" merge-base --is-ancestor "$old" "$new" 2>/dev/null; then
    ahead="$(git -C "$repo" rev-list --count "$new..$old" 2>/dev/null || echo ?)"
    behind="$(git -C "$repo" rev-list --count "$old..$new" 2>/dev/null || echo ?)"
    echo "skipped: diverged from origin/$def ($ahead ahead, $behind behind)"; return 3
  fi
  n="$(git -C "$repo" rev-list --count "$old..$new" 2>/dev/null || echo ?)"
  # the fetch can take seconds and someone may be working here meanwhile: look again right before the merge
  rs-ready "$repo" "$def" || return 3
  if ! err="$(LC_ALL=C git -C "$repo" -c gc.auto=0 -c merge.autoStash=false merge --ff-only --no-overwrite-ignore --quiet \
      "refs/remotes/origin/$def" 2>&1 >/dev/null)"; then
    case "$err" in
      *"local changes"*"would be overwritten"*) echo "skipped: modified or staged tracked files"; return 3 ;;
      *"would be overwritten"*|*"would lose untracked"*) echo "skipped: untracked or ignored files would be overwritten"; return 3 ;;
      *index.lock*) echo "skipped: git is busy (index.lock)"; return 3 ;;
    esac
    echo "failed: fast-forward refused"; return 1
  fi
  echo "synced ${old:0:7}..${new:0:7} ($n commits)"
  return 0
}

# rs-gate <repo>: 0 when the repo has this session's profile and GitHub account, else 1 (unknown counts as other)
function rs-gate() {
  local path="$1" here prof acct pv av
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  prof="${CCXP_REPO_PROFILE_SH:-$here/../../agent-pairing/scripts/repo-profile.sh}"
  acct="${CCXP_REPO_ACCOUNT_SH:-$here/../../agent-pairing/scripts/repo-account.sh}"
  pv="$(bash "$prof" "$path" 2>/dev/null | awk 'NR==1{print $1}' || true)"
  av="$(bash "$acct" "$path" 2>/dev/null | awk 'NR==1{print $1}' || true)"
  [ "$pv" = same ] && [ "$av" = same ]
}

# rs-report <name> <line> <quiet>: print the result line; quiet prints only skipped/failed
function rs-report() {
  case "$2" in
    skipped:*|failed:*) printf '%s: %s\n' "$1" "$2" ;;
    *) [ "${3:-0}" = 1 ] || printf '%s: %s\n' "$1" "$2" ;;
  esac
}

function repo-sync-main() {
  local here mode=all name="" path="" quiet=0 rc=0 line r p other=0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) [ -z "$name" ] || { echo "repo sync: a name and --all together" >&2; return 2; }; mode=all; shift ;;
      --quiet) quiet=1; shift ;;
      --path) [ $# -ge 2 ] || { echo "repo sync: --path needs a value" >&2; return 2; }; mode=path; path="$2"; shift 2 ;;
      -*) echo "repo sync: unknown flag $1 (usage: sync [<name>|--all])" >&2; return 2 ;;
      *) [ -z "$name" ] || { echo "repo sync: one name only" >&2; return 2; }; [ "$mode" = path ] || mode=name; name="$1"; shift ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || { echo "repo sync: jq is required" >&2; return 2; }

  if [ "$mode" = path ]; then
    path="$(git -C "$path" rev-parse --show-toplevel 2>/dev/null)" || { echo "repo sync: $path is not a git repo" >&2; return 2; }
    # same gate as the registry modes: another profile or GitHub account (or unknown) is never touched
    rs-gate "$path" || { [ "$quiet" = 1 ] || echo "repo sync: $(basename "$path") is of another profile or GitHub account; nothing touched" >&2; return 0; }
    line="$(rs-one "$path")" && r=0 || r=$?
    rs-report "$(basename "$path")" "$line" "$quiet"
    [ "$r" -ne 1 ] || rc=1
    return "$rc"
  fi

  if [ "$mode" = name ]; then
    p="$(bash "$here/../../_repos/repos.sh" resolve "$name" 2>/dev/null | head -n 1)" || true
    [ -n "$p" ] && [ -d "$p" ] || { echo "repo sync: no registered repo matches '$name' (try /repo list or /repo scan)" >&2; return 4; }
    if ! rs-gate "$p"; then
      echo "repo sync: refused: $(basename "$p") uses a different CLAUDE_CONFIG_DIR or GitHub account (or the check is unknown); nothing touched" >&2
      return 7
    fi
    line="$(rs-one "$p")" && r=0 || r=$?
    rs-report "$(basename "$p")" "$line" "$quiet"
    [ "$r" -ne 1 ] || rc=1
    return "$rc"
  fi

  # all: registered repos (profile registry), same profile and account only
  # shellcheck source=/dev/null
  source "$here/../../_repos/repos.sh"
  local reg
  reg="$(repos-registry-read)" || return $?
  while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    if ! rs-gate "$p"; then other=$((other + 1)); continue; fi
    line="$(rs-one "$p")" && r=0 || r=$?
    rs-report "$(basename "$p")" "$line" "$quiet"
    [ "$r" -ne 1 ] || rc=1
  done <<<"$(printf '%s' "$reg" | jq -r '.repos // [] | .[].path' 2>/dev/null)"
  [ "$other" -eq 0 ] || printf '(%s registered repo(s) of another profile or GitHub account not touched)\n' "$other"
  return "$rc"
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -uo pipefail
  repo-sync-main "$@"
  exit $?
fi
