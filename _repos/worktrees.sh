#!/usr/bin/env bash
# _repos/worktrees.sh — worktree lifecycle: list linked worktrees with a verdict,
# and sweep the stale ones (T20261211-255564). Convention: _repos/README.md "Worktrees".
#
# Usage (also sourceable):
#   worktrees.sh list  [--repo DIR]
#   worktrees.sh sweep [--repo DIR] [--apply] [--min-age HOURS]
#
# list   one row per linked worktree: STATE<TAB>KIND<TAB>BRANCH<TAB>PATH<TAB>REASON
#        STATE = stale | keep ; KIND = job | legacy | other (see README).
# sweep  DRY RUN by default: prints what it would remove, changes nothing.
#        --apply removes the stale ones. Only `job` and `legacy` kinds are ever
#        removed; `other` worktrees (the owner's own) are always kept.
#
# A worktree is KEPT when any of these holds (fail closed: an unreadable check keeps it):
#   - it is the main worktree, locked, prunable-missing, or on a detached HEAD
#   - uncommitted changes, including untracked files
#   - commits not on origin's default branch (unpushed or unmerged work). Merged means
#     an ancestor of origin/<default> OR every commit's patch is already there
#     (`git cherry`, covers rebase merges); a commit only the branch has (pushed or
#     not) keeps it, so no commit is ever lost. Git-ignored files are not checked: they
#     travel to the Trash with the directory and can be restored from there.
#   - a live process has its cwd inside it (lsof; when lsof is missing everything is kept)
#   - its newest activity (HEAD/index mtime) is younger than --min-age hours (default 24)
#
# Removal mechanism (nothing is deleted outright): the directory is moved to the Trash
# with agent-pairing/scripts/trash.sh (override: CCXP_TRASH_SH), and only after that
# succeeded `git worktree prune` drops the now-missing registration (`git worktree
# remove` needs the directory, which is already gone; the prune also drops any other
# registration whose directory is missing, which `list` reports as such). A failed trash keeps the
# worktree. The local branch is left for /cleanup-branch.
# Exit: 0 ok | 1 a removal failed | 2 usage / not a git repo.

function _wt_die() { echo "worktrees: $*" >&2; return 2; }

function _wt_default() {
  local d
  d="$(git -C "$1" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" || d=""
  if [[ -z "$d" ]]; then
    git -C "$1" show-ref -q --verify refs/remotes/origin/main && d="origin/main" || d="origin/master"
  fi
  printf '%s\n' "$d"
}

function _wt_pdir() { (cd -P "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }

# _wt_kind <main-root> <path>: job | legacy | other
function _wt_kind() {
  local root="$1" p="$2" base
  base="$(basename "$root")"
  case "$p" in
    "$root"/.claude/worktrees/*) echo job ;;
    "$(dirname "$root")/$base"-wt-*) echo legacy ;;
    *) echo other ;;
  esac
}

# _wt_busy <path>: 0 when a process has its cwd inside <path>; 2 when it cannot tell.
function _wt_busy() {
  command -v lsof >/dev/null 2>&1 || return 2
  local out n
  out="$(lsof -a -d cwd -Fn 2>/dev/null)" || return 2
  while IFS= read -r n; do
    [[ "$n" == n* ]] || continue
    n="${n#n}"
    [[ "$n" == "$1" || "$n" == "$1"/* ]] && return 0
  done <<<"$out"
  return 1
}

function _wt_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

# _wt_verdict <root> <default> <path> <branch> <flags>: prints "stale|keep<TAB>reason"
function _wt_verdict() {
  local root="$1" def="$2" p="$3" br="$4" flags="$5" min_age="$6"
  [[ "$flags" == *locked* ]] && { printf 'keep\tlocked\n'; return; }
  [[ "$flags" == *prunable* || ! -d "$p" ]] && { printf 'keep\tmissing directory (git worktree prune)\n'; return; }
  [[ -n "$br" ]] || { printf 'keep\tdetached HEAD\n'; return; }
  local st
  st="$(git -C "$p" status --porcelain 2>/dev/null)" || { printf 'keep\tstatus unreadable\n'; return; }
  [[ -z "$st" ]] || { printf 'keep\tuncommitted changes\n'; return; }
  git -C "$root" rev-parse -q --verify "$def" >/dev/null 2>&1 || { printf 'keep\tno %s\n' "$def"; return; }
  local merged=""
  if git -C "$root" merge-base --is-ancestor "$br" "$def" 2>/dev/null; then merged="merged"
  else
    local ch
    if ch="$(git -C "$root" cherry "$def" "$br" 2>/dev/null)" && ! grep -q '^+' <<<"$ch"; then
      merged="merged (patches in $def)"
    fi
  fi
  [[ -n "$merged" ]] || { printf 'keep\tunmerged commits\n'; return; }
  local rc=0; _wt_busy "$p" || rc=$?
  [[ $rc == 1 ]] || { printf 'keep\t%s\n' "$([[ $rc == 0 ]] && echo 'in use by a live process' || echo 'cannot check live use')"; return; }
  local gd newest m age f
  gd="$(git -C "$p" rev-parse --path-format=absolute --git-dir 2>/dev/null)" || gd=""
  [[ -n "$gd" ]] || { printf 'keep\tcannot read activity time\n'; return; }
  newest=0
  for f in "$gd/HEAD" "$gd/index"; do [[ -e "$f" ]] && { m="$(_wt_mtime "$f")"; (( m > newest )) && newest=$m; }; done
  (( newest > 0 )) || { printf 'keep\tcannot read activity time\n'; return; }
  age=$(( ( $(date +%s) - newest ) / 3600 ))
  (( age >= min_age )) || { printf 'keep\tactive %sh ago (< %sh)\n' "$age" "$min_age"; return; }
  [[ "$merged" == merged* ]] && printf 'stale\t%s' "$merged"
  git -C "$root" for-each-ref --format='%(upstream:track)' "refs/heads/$br" 2>/dev/null | grep -q gone && printf ', remote branch gone'
  printf '\n'
}

# _wt_rows <root> <min-age>: STATE KIND BRANCH PATH REASON (tab separated), linked worktrees only
function _wt_rows() {
  local root="$1" min_age="$2" def line path="" br="" flags="" first=1 v kind
  def="$(_wt_default "$root")"
  _wt_emit() {
    [[ -n "$path" ]] || return 0
    if (( first )); then first=0; path=""; br=""; flags=""; return 0; fi
    kind="$(_wt_kind "$root" "$path")"
    if [[ "$kind" == other ]]; then v=$'keep\tnot a managed worktree location'
    else v="$(_wt_verdict "$root" "$def" "$path" "$br" "$flags" "$min_age")"; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "${v%%$'\t'*}" "$kind" "${br:-"(detached)"}" "$path" "${v#*$'\t'}"
    path=""; br=""; flags=""
  }
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) _wt_emit; path="${line#worktree }" ;;
      "branch "*) br="${line#branch refs/heads/}" ;;
      locked*) flags="$flags locked" ;;
      prunable*) flags="$flags prunable" ;;
    esac
  done < <(git -C "$root" worktree list --porcelain; echo)
  _wt_emit
}

function wt_main() {
  local cmd="${1:-}"; shift || true
  local repo="." apply=0 min_age=24
  while (( $# )); do
    case "$1" in
      --repo) [[ -n "${2:-}" ]] || { _wt_die "--repo needs a value"; return 2; }; repo="$2"; shift 2 ;;
      --apply) apply=1; shift ;;
      --min-age) min_age="${2:-}"; [[ "$min_age" =~ ^[0-9]+$ ]] || { _wt_die "--min-age needs whole hours"; return 2; }; shift 2 ;;
      *) _wt_die "unknown argument: $1"; return 2 ;;
    esac
  done
  [[ "$cmd" == list || "$cmd" == sweep ]] || { echo "usage: worktrees.sh list|sweep [--repo DIR] [--apply] [--min-age HOURS]" >&2; return 2; }
  [[ "$cmd" == sweep || $apply == 0 ]] || { _wt_die "--apply only applies to sweep"; return 2; }
  local root
  root="$(git -C "$repo" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [[ -n "$root" ]] || { _wt_die "not a git repository: $repo"; return 2; }
  root="$(_wt_pdir "$root")"
  local rows
  rows="$(_wt_rows "$root" "$min_age")"
  if [[ "$cmd" == list ]]; then [[ -z "$rows" ]] || printf '%s\n' "$rows"; return 0; fi

  local trash="${CCXP_TRASH_SH:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-pairing/scripts/trash.sh}"
  local state kind br path reason n=0 rc=0
  while IFS=$'\t' read -r state kind br path reason; do
    [[ "$state" == stale ]] || continue
    n=$((n + 1))
    if (( ! apply )); then printf 'would remove\t%s\t%s\t%s\n' "$kind" "$path" "$reason"; continue; fi
    if bash "$trash" --label worktree-sweep "$path" >&2 && [[ ! -e "$path" ]]; then
      git -C "$root" worktree prune
      printf 'removed\t%s\t%s\t%s\n' "$kind" "$path" "$reason"
    else
      printf 'kept (trash failed)\t%s\t%s\n' "$kind" "$path"; rc=1
    fi
  done <<<"$rows"
  (( apply )) || echo "dry run: $n stale worktree(s); nothing changed (re-run with --apply)"
  (( n > 0 )) || echo "no stale worktrees"
  return $rc
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -uo pipefail
  wt_main "$@"
fi
