#!/usr/bin/env bash
# _worktree/self-isolate.sh — one worktree per task/PR for skills that write to a
# repo (T20261020-260751). Skills call it so isolation does not depend on the
# dispatcher remembering `isolation: "worktree"`.
#
# Usage (also sourceable):
#   self-isolate.sh isolated [--no-isolate]  exit 0 = already isolated or opted out (skip acquire), 1 = acquire
#   self-isolate.sh acquire <id> <slug>      print the worktree path (idempotent); non-zero on any git failure
#   self-isolate.sh carry <path> [--since <oid>]
#                                            stage in the worktree <path> what the current clone changed since its fork from
#                                            <path>'s HEAD (or since <oid>): commits, edits, deletions, new files. The current
#                                            clone is only read. 0 carried | 1 clashes (files named) | 3 nothing to carry.
#   self-isolate.sh release <path>           remove the worktree (and its branch when empty and unpushed); no-op when already gone.
#                                            A worktree that holds a file or commit found nowhere else stays (exit 0, one
#                                            line says what and where: only-here.sh); git-ignored files go to the Trash.
#                                            A main working tree (the clone itself) is never removed (exit 1).
#
# Path: <repo-root>/.claude/worktrees/t<id>-<slug> (same name T20261211-255564 adopts).
# Env: WS_NO_ISOLATE=1 or DRIVE_NO_ISOLATE=1 opts out (interactive, or a caller that
# already owns an isolated clone such as /autopilot's dispatch clone).
# Never falls back to the ambient clone: a failed acquire is an error, not a skip.

# shellcheck source=_worktree/only-here.sh
source "$(dirname "${BASH_SOURCE[0]}")/only-here.sh"

function ws_already_isolated() {
  local a
  for a in "$@"; do [[ "$a" == "--no-isolate" ]] && return 0; done
  [[ "${WS_NO_ISOLATE:-}" == "1" || "${DRIVE_NO_ISOLATE:-}" == "1" ]] && return 0
  local gd cd
  gd="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" || return 1
  cd="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  # A linked worktree has its own git-dir under <common>/worktrees/<name>.
  [[ "$gd" != "$cd" ]]
}

function _ws_main_root() {
  # The main working tree, even when called from inside a linked worktree (first entry of the list).
  local r
  r="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [[ -n "$r" ]] || return 1
  printf '%s\n' "$r"
}

# _ws_registered <root> <path>: 0 when <path> is a registered worktree of <root> (symlink-safe).
function _ws_registered() {
  local root="$1" path="$2" want entry have
  want="$(cd -P "$path" 2>/dev/null && pwd -P)" || want="$path"
  while IFS= read -r entry; do
    have="$(cd -P "$entry" 2>/dev/null && pwd -P)" || have="$entry"
    [[ "$have" == "$want" ]] && return 0
  done < <(git -C "$root" worktree list --porcelain | sed -n 's/^worktree //p')
  return 1
}

# Keep .claude/worktrees out of the main clone's `git status` (local, untracked exclude file).
function _ws_exclude() {
  local f
  f="$(git -C "$1" rev-parse --path-format=absolute --git-path info/exclude 2>/dev/null)" || return 0
  mkdir -p "$(dirname "$f")" 2>/dev/null || return 0
  grep -qxF '/.claude/worktrees/' "$f" 2>/dev/null && return 0
  [ ! -s "$f" ] || [ -z "$(tail -c1 "$f")" ] || echo >> "$f"   # never glue to the user's last line
  echo '/.claude/worktrees/' >> "$f"
}

function ws_acquire() {
  local id="${1:-}" slug="${2:-}"
  if [[ -z "$id" || -z "$slug" || ! "$id$slug" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "ws_acquire: usage: acquire <id> <filesystem-safe-slug>" >&2; return 2
  fi
  local root branch path
  id="${id#[Tt]}"   # accept T<id> or the bare id: the branch is t<id>-<slug>
  root="$(_ws_main_root)" || { echo "ws_acquire: not a git repository" >&2; return 1; }
  branch="t${id}-${slug}"; path="$root/.claude/worktrees/$branch"
  if _ws_registered "$root" "$path"; then
    echo "$path"; return 0
  fi
  [[ -e "$path" ]] && { echo "ws_acquire: $path exists and is not a registered worktree" >&2; return 1; }
  git -C "$root" remote get-url origin >/dev/null 2>&1 \
    || { echo "ws_acquire: no origin remote; use --no-isolate" >&2; return 3; }
  local base
  base="$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
  git -C "$root" fetch -q origin "${base#origin/}" >&2 || { echo "ws_acquire: fetch failed" >&2; return 1; }
  _ws_exclude "$root"
  if git -C "$root" show-ref -q --verify "refs/heads/$branch"; then
    # A released or half-removed earlier run left the branch: resume on it, never reset it.
    git -C "$root" worktree add -q "$path" "$branch" >&2 \
      || { echo "ws_acquire: worktree add failed (branch $branch is checked out elsewhere?)" >&2; return 1; }
  else
    git -C "$root" worktree add -q "$path" -b "$branch" "$base" >&2 \
      || { echo "ws_acquire: worktree add failed" >&2; return 1; }
  fi
  echo "ws_acquire: created" >&2   # callers release a verdict-refused worktree only when this run created it
  echo "$path"
}

# The change is the difference from the fork point, never from the fetched tip: a clone behind
# origin must not carry other people's commits back as deletions (T20261230-380895).
function ws_carry() {
  local work="${1:-}" since="" src base tmp tree commit
  [[ -n "$work" ]] || { echo "ws_carry: usage: carry <path> [--since <oid>]" >&2; return 2; }
  shift
  if [[ $# -gt 0 ]]; then
    [[ $# == 2 && "$1" == --since ]] || { echo "ws_carry: unknown argument: $1" >&2; return 2; }
    since="$2"
  fi
  src="$(git rev-parse --show-toplevel)" || return 2
  [[ -z "$(git -C "$src" ls-files -u)" ]] || { echo "ws_carry: $src has unresolved conflicts: finish or abort that first" >&2; return 2; }
  base="$(git -C "$work" rev-parse -q --verify HEAD)" || { echo "ws_carry: $work is not a worktree" >&2; return 2; }
  [[ -z "$(git -C "$work" status --porcelain)" ]] || { echo "ws_carry: $work is not clean" >&2; return 2; }
  local fork
  fork="$(git -C "$src" merge-base HEAD "$base")" || { echo "ws_carry: no common commit with $work" >&2; return 2; }
  since="$(git -C "$src" rev-parse -q --verify "${since:-$fork}^{commit}")" || { echo "ws_carry: unknown commit" >&2; return 2; }
  # the default branch merged into the clone after <since> is not part of the change either
  if ! git -C "$src" merge-base --is-ancestor "$fork" "$since"; then
    local known
    known="$(git -C "$src" merge-tree --write-tree "$since" "$fork")" \
      || { echo "ws_carry: $since and the merged default branch clash: carry by hand" >&2; return 1; }
    since="$(git -C "$src" commit-tree "$known" -p "$since" -m "already there")" || return 2
  fi
  # the state of the clone as one tree, built in a throwaway index so the real one is not touched
  tmp="$(mktemp -d)" || return 2
  # -p: a newer copy would make git trust the file times and miss an edit made in the same second
  cp -p "$(git -C "$src" rev-parse --path-format=absolute --git-path index)" "$tmp/index" 2>/dev/null || true
  tree="$(GIT_INDEX_FILE="$tmp/index" git -C "$src" add -A && GIT_INDEX_FILE="$tmp/index" git -C "$src" write-tree)" || tree=""
  command rm -rf "$tmp"
  [[ -n "$tree" ]] || { echo "ws_carry: cannot read the changes in $src (an unfinished merge?)" >&2; return 2; }
  if [[ "$tree" == "$(git -C "$src" rev-parse "$since^{tree}")" ]]; then
    echo "ws_carry: nothing to carry" >&2
    return 3
  fi
  commit="$(git -C "$src" commit-tree "$tree" -p "$since" -m "carry-over")" || return 2
  if ! git -C "$work" cherry-pick --no-commit "$commit" >/dev/null 2>&1; then
    echo "ws_carry: the change clashes with $(git -C "$work" rev-parse --short HEAD) in: $(git -C "$work" diff --name-only --diff-filter=U | paste -sd ' ' -). Nothing in $src was changed; resolve it in $work." >&2
    return 1
  fi
}

function ws_release() {
  local path="${1:-}"
  [[ -n "$path" ]] || { echo "ws_release: usage: release <path>" >&2; return 2; }
  # a git hook exports these, and they would override every -C below
  unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE
  # `release .` from inside: git would read a relative path from the main clone, not from here
  if [[ -d "$path" ]]; then path="$(CDPATH= cd -P -- "$path" >/dev/null && pwd -P)" || return 1; fi
  # Run from the worktree's main repo; the caller may be standing inside the path.
  local root
  if git -C "$path" rev-parse --git-common-dir >/dev/null 2>&1; then
    root="$(git -C "$path" worktree list --porcelain | sed -n '1s/^worktree //p')"
  else
    root="$(_ws_main_root 2>/dev/null)" || return 0
  fi
  local branch=""
  if [[ -d "$path" ]] && _ws_registered "$root" "$path"; then
    # the list of worktrees names the main one too, first: that is the clone itself, never to be removed
    if [[ "$path" -ef "$root" ]]; then
      echo "ws_release: kept $path: it is a main working tree, not a linked worktree" >&2
      return 1
    fi
    local why
    if ! why="$(oh_worktree "$path")"; then
      echo "ws_release: kept $path: $why" >&2
      return 0
    fi
    branch="$(git -C "$path" symbolic-ref -q --short HEAD 2>/dev/null || true)"
    if ! _ws_remove "$root" "$path"; then
      echo "ws_release: kept $path: git or the Trash refused to remove it (see above)" >&2
      return 1
    fi
  fi
  git -C "$root" worktree prune
  [[ -z "$branch" ]] || _ws_drop_empty_branch "$root" "$branch"
}

# _ws_remove <root> <path>: `git worktree remove` without --force, so a file written since the
# check stops it. Ignored files and submodules would be deleted with it: then use the Trash.
function _ws_remove() {
  local root="$1" path="$2" extra
  # --untracked-files: a user's status.showUntrackedFiles=no must not hide the ignored files
  extra="$(git -C "$path" status --porcelain --untracked-files=normal --ignored 2>/dev/null)" || return 1
  extra+="$(_oh_gitlinks "$path")"
  if [[ -z "$extra" ]]; then
    git -C "$root" worktree remove "$path" >&2
  else
    [[ ! -f "$(git -C "$path" rev-parse --path-format=absolute --git-dir)/locked" ]] || return 1
    oh_trash worktree-release "$path"
  fi
}

# _ws_drop_empty_branch <root> <branch>: delete a branch that carries no work: no commit beyond
# origin's default branch and never pushed (T20261216-360417). Anything else is kept for a resume.
function _ws_drop_empty_branch() {
  local root="$1" branch="$2" base
  git -C "$root" show-ref -q --verify "refs/heads/$branch" || return 0
  base="$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
  git -C "$root" rev-parse -q --verify "$base" >/dev/null 2>&1 || return 0
  [[ "$branch" != "${base#origin/}" ]] || return 0
  git -C "$root" show-ref -q --verify "refs/remotes/origin/$branch" && return 0
  [[ "$(git -C "$root" rev-list --count "$base..$branch" 2>/dev/null)" == "0" ]] || return 0
  # Checked above that nothing is lost, so force past -d's "merged into HEAD" test (HEAD may lag origin).
  git -C "$root" branch -q -D "$branch" >/dev/null 2>&1 \
    && echo "ws_release: removed empty branch $branch" >&2
  return 0
}

function ws_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    isolated) ws_already_isolated "$@" ;;
    acquire) ws_acquire "$@" ;;
    carry) ws_carry "$@" ;;
    release) ws_release "$@" ;;
    *) echo "usage: self-isolate.sh isolated | acquire <id> <slug> | carry <path> [--since <oid>] | release <path>" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  ws_main "$@"
fi
