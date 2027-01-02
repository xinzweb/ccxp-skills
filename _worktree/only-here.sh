#!/usr/bin/env bash
# _worktree/only-here.sh — the one question every cleanup path asks before it removes anything:
# does this branch, detached HEAD, worktree or clone hold a commit or file that exists nowhere
# else? (T20261230-965472) Callers: /pr cleanup, /ccxp Phase 0, self-isolate release, /autopilot.
#
# Usage (also sourceable):
#   only-here.sh branch <repo> <branch>   the branch is about to be deleted
#   only-here.sh worktree <path>          the worktree is about to go (its branch stays)
#   only-here.sh clone <path>             the whole clone is about to go
#   only-here.sh remove-clone [--aside] <path>...
#       Move each clone that holds nothing only here to the Trash. One that holds something
#       stays (--aside: renamed to <path>-kept-<time>, so a fresh clone can take its place).
#
# Exit: 0 nothing only here (remove-clone: all removed) | 10 it holds something, or that could
# not be told (one line says what and where; it stays) | 2 usage. The oh_* functions tell the
# two apart: 10 holds something, 11 cannot tell. Only 0 allows a removal.
#
# A commit exists elsewhere when, after a fetch: a remote-tracking ref reaches it; or origin
# has a ref at it (pull request heads included); or every patch is already on origin's default
# branch; or a merged pull request of the same branch holds it (its head contains it, or all
# its patches). The last is what the pull request merged, never what main looks like today.
# A file exists only here when git status shows it (changed or untracked). Git-ignored files
# are not asked about: a removal that would take one goes through the Trash.
# Env: GH_SCRIPT overrides gh.

_OH_REPO="" _OH_DEFAULT="" _OH_LS="" _OH_REMOTES=()
_OH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # at load time: a caller may cd later

# _oh_prepare <repo>: fetch every remote once per repo; 11 when origin cannot be read. Call it
# outside $( ) when several questions follow, so that one fetch serves them all.
function _oh_prepare() {
  local repo="$1" key r
  key="$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
    || { echo "cannot read the repository at $repo"; return 11; }
  [[ "$key" == "$_OH_REPO" ]] && return 0
  _OH_REPO="" _OH_REMOTES=()
  git -C "$repo" fetch -q --prune origin >/dev/null 2>&1 \
    || { echo "cannot fetch origin (no network?), so what is pushed is unknown"; return 11; }
  _OH_REMOTES=(--remotes=origin)
  while IFS= read -r r; do
    [[ "$r" == origin ]] && continue
    # a remote that does not answer is not trusted to hold anything
    git -C "$repo" fetch -q --prune "$r" >/dev/null 2>&1 && _OH_REMOTES+=("--remotes=$r")
  done < <(git -C "$repo" remote)
  _OH_LS="$(git -C "$repo" ls-remote origin 2>/dev/null)" \
    || { echo "cannot list the refs of origin"; return 11; }
  _OH_DEFAULT="$(git -C "$repo" ls-remote --symref origin HEAD 2>/dev/null | sed -n 's|^ref: refs/heads/\(.*\)[[:space:]]HEAD$|\1|p')"
  [[ -z "$_OH_DEFAULT" ]] || _OH_DEFAULT="origin/$_OH_DEFAULT"
  _OH_REPO="$key"
}

# _oh_patches_in <repo> <upstream> <tip>: every commit of <tip> is in <upstream>, as itself or
# as the same patch. Both of git's answers must agree: `cherry` knows binary files but ignores
# white space, `patch-id --verbatim` keeps it. A merge commit has no patch, so it never counts.
function _oh_patches_in() {
  local repo="$1" up="$2" tip="$3" merges cherry count mine theirs
  [[ -n "$up" ]] || return 1
  merges="$(git -C "$repo" rev-list --merges --count "$up..$tip" 2>/dev/null)" || return 1
  [[ "$merges" == 0 ]] || return 1
  cherry="$(git -C "$repo" cherry "$up" "$tip" 2>/dev/null)" || return 1
  ! grep -q '^+' <<<"$cherry" || return 1
  count="$(git -C "$repo" rev-list --count "$up..$tip" 2>/dev/null)" || return 1
  mine="$(_oh_patch_ids "$repo" "$up..$tip")" || return 1
  [[ "$count" == "$(grep -c . <<<"$mine")" || "$count" == 0 ]] || return 1
  theirs="$(_oh_patch_ids "$repo" "$tip..$up")" || return 1
  [[ -z "$(comm -23 <(grep . <<<"$mine" | sort -u) <(grep . <<<"$theirs" | sort -u))" ]]
}

function _oh_patch_ids() {
  git -C "$1" log -p --no-color --no-merges --no-ext-diff --no-textconv --full-index --format='commit %H' "$2" 2>/dev/null \
    | git patch-id --verbatim | cut -d' ' -f1
  [[ "${PIPESTATUS[0]}${PIPESTATUS[1]}" == 00 ]]
}

# _oh_commit <repo> <oid> <branch or "">: 0 it exists elsewhere, 10 only here, 11 cannot tell.
function _oh_commit() {
  local repo="$1" tip="$2" branch="$3" only prs err num head
  _oh_prepare "$repo" || return 11
  only="$(git -C "$repo" rev-list "$tip" --not "${_OH_REMOTES[@]}" 2>/dev/null)" \
    || { echo "cannot read its commits"; return 11; }
  [[ -n "$only" ]] || return 0
  awk -v t="$tip" '$1==t{f=1} END{exit !f}' <<<"$_OH_LS" && return 0
  _oh_patches_in "$repo" "$_OH_DEFAULT" "$tip" && return 0
  # a branch is looked up by its name, a detached HEAD by its commit
  local -a by=(--search "$tip")
  [[ -z "$branch" ]] || by=(--head "$branch")
  err="$(mktemp)" || { echo "cannot make a temporary file"; return 11; }
  if ! prs="$(cd "$repo" && "${GH_SCRIPT:-gh}" pr list "${by[@]}" --state merged --limit 30 --json number,headRefOid 2>"$err")" \
    || ! prs="$(jq -r '.[] | "\(.number) \(.headRefOid)"' <<<"$prs" 2>>"$err")"; then
    echo "cannot ask gh about merged pull requests: $(tr '\n' ' ' <"$err")"
    command rm -f "$err"; return 11
  fi
  command rm -f "$err"
  while read -r num head; do
    [[ -n "$head" ]] || continue
    git -C "$repo" cat-file -e "$head^{commit}" 2>/dev/null \
      || git -C "$repo" fetch -q origin "refs/pull/$num/head" >/dev/null 2>&1 || continue
    git -C "$repo" merge-base --is-ancestor "$tip" "$head" 2>/dev/null && return 0
    _oh_patches_in "$repo" "$head" "$tip" && return 0
  done <<<"$prs"
  echo "$(grep -c . <<<"$only") commit(s) exist only here (newest $(git -C "$repo" log -1 --format='%h "%s"' "$tip"))"
  return 10
}

# oh_held <repo> <branch>: the worktree that has the branch checked out, if any.
function oh_held() {
  git -C "$1" worktree list --porcelain 2>/dev/null \
    | awk -v want="branch refs/heads/$2" '/^worktree /{p=substr($0,10)} $0==want && !found{print p; found=1}'
}

function oh_branch() {
  local repo="$1" branch="$2" tip
  tip="$(git -C "$repo" rev-parse -q --verify "refs/heads/$branch^{commit}")" \
    || { echo "cannot read branch $branch"; return 11; }
  _oh_commit "$repo" "$tip" "$branch"
}

# oh_delete_gone <repo> <branch list> [--dry-run]: delete each branch that holds nothing only
# here; every other one stays with one line. Sets OH_DELETED, and OH_DUE (the dry-run list).
function oh_delete_gone() {
  local repo="$1" list="$2" dry="${3:-}" b held why
  OH_DELETED=0 OH_DUE=""
  _oh_prepare "$repo" >/dev/null || true   # one fetch for all; a failure is told per branch
  while IFS= read -r b <&6; do
    [[ -n "$b" ]] || continue
    held="$(oh_held "$repo" "$b")"
    if [[ -n "$held" ]]; then echo "kept $b: checked out in $held"; continue; fi
    if ! why="$(oh_branch "$repo" "$b")"; then echo "kept $b: $why"; continue; fi
    if [[ "$dry" == --dry-run ]]; then OH_DUE+="$b"$'\n'; continue; fi
    if git -C "$repo" branch -D "$b"; then OH_DELETED=$((OH_DELETED + 1)); else echo "kept $b: git refused to delete it"; fi
  done 6<<<"$list"
}

# _oh_gitlinks <worktree>: the recorded submodules and nested repositories, with .gitmodules or not.
function _oh_gitlinks() {
  # -z: git would quote a path with a quote or a backslash, and the submodule would be missed
  git -C "$1" ls-files -s -z 2>/dev/null | tr '\0' '\n' | sed -n 's/^160000 [0-9a-f]* 0\t//p'
}

# _oh_files <worktree>: changed or untracked files, or a half-done git operation.
function _oh_files() {
  local p="$1" st gd f
  st="$(git -C "$p" -c core.quotePath=false status --porcelain --untracked-files=all --ignore-submodules=none 2>/dev/null)" \
    || { echo "cannot read the status of $p"; return 11; }
  # " M <submodule>" is not a file of this repository: a pull moved the recorded commit, or the
  # submodule holds something, and _oh_submodules asks inside it
  while IFS= read -r f; do
    [[ -n "$f" ]] && st="$(grep -vxF " M $f" <<<"$st" || true)"
  done < <(_oh_gitlinks "$p")
  if [[ -n "$st" ]]; then
    echo "$(grep -c . <<<"$st") uncommitted or untracked file(s) in $p: $(sed -n '1,3s/^...//p' <<<"$st" | paste -sd ' ' -)"
    return 10
  fi
  gd="$(git -C "$p" rev-parse --path-format=absolute --git-dir 2>/dev/null)" || { echo "cannot read $p"; return 11; }
  for f in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG; do
    [[ ! -e "$gd/$f" ]] || { echo "a rebase, merge, cherry-pick or bisect is under way in $p"; return 10; }
  done
}

# _oh_detached <worktree>: a detached HEAD that no local branch or tag reaches goes with it.
function _oh_detached() {
  local p="$1" head
  git -C "$p" symbolic-ref -q HEAD >/dev/null && return 0
  head="$(git -C "$p" rev-parse -q --verify HEAD)" || { echo "cannot read HEAD of $p"; return 11; }
  [[ -z "$(git -C "$p" for-each-ref --count=1 --contains "$head" refs/heads refs/tags)" ]] || return 0
  _oh_commit "$p" "$head" ""
}

# _oh_refs <repo>: every local branch, tag and stash of a repository that is about to go.
function _oh_refs() {
  local repo="$1" ref oid why rc n
  n="$(git -C "$repo" stash list 2>/dev/null | grep -c . || true)"
  [[ "$n" == 0 ]] || { echo "$n stash(es) in $repo"; return 10; }
  # refs on stdin would be eaten by git fetch inside the loop: hence descriptor 4
  while read -r ref oid <&4; do
    rc=0
    case "$ref" in
      refs/heads/*) why="$(_oh_commit "$repo" "$oid" "${ref#refs/heads/}")" || rc=$? ;;
      *) why="$(_oh_commit "$repo" "$oid" "")" || rc=$? ;;
    esac
    [[ "$rc" == 0 ]] || { echo "${ref#refs/*/} in $repo: $why"; return "$rc"; }
  done 4< <(git -C "$repo" for-each-ref --format='%(refname) %(if)%(*objectname)%(then)%(*objectname)%(else)%(objectname)%(end)' refs/heads refs/tags)
}

# _oh_submodules <worktree>: a submodule's own repository goes with the worktree.
function _oh_submodules() {
  local p="$1" links path sub why rc
  links="$(_oh_gitlinks "$p")" || { echo "cannot read the submodules of $p"; return 11; }
  while IFS= read -r path <&3; do
    sub="$p/$path"
    [[ -n "$path" && -e "$sub/.git" ]] || continue
    rc=0
    why="$(_oh_files "$sub")" || rc=$?
    [[ "$rc" != 0 ]] || why="$(_oh_detached "$sub")" || rc=$?
    [[ "$rc" != 0 ]] || why="$(_oh_refs "$sub")" || rc=$?
    [[ "$rc" != 0 ]] || why="$(_oh_submodules "$sub")" || rc=$?
    [[ "$rc" == 0 ]] || { echo "submodule $sub: $why"; return "$rc"; }
  done 3<<<"$links"
}

function oh_worktree() {
  local p="$1" top
  # a folder that lost its .git file is read as the clone around it: nothing about it can be told
  if ! { top="$(git -C "$p" rev-parse --show-toplevel 2>/dev/null)" && [[ "$top" -ef "$p" ]]; }; then
    echo "$p is not a work tree of its own (is its .git file missing?), so what it holds cannot be told"
    return 11
  fi
  _oh_files "$p" && _oh_submodules "$p" && _oh_detached "$p"
}

function oh_clone() {
  local p="$1" wt rc=0 why
  [[ -d "$p/.git" ]] || { echo "cannot tell: $p is not a clone of its own"; return 11; }
  while IFS= read -r wt <&5; do
    [[ -d "$wt" ]] || continue   # a removed worktree left its branch, which _oh_refs reads
    _oh_files "$wt" || return $?
    _oh_submodules "$wt" || return $?
    _oh_detached "$wt" || return $?
  done 5< <(git -C "$p" worktree list --porcelain | sed -n 's/^worktree //p')
  _oh_prepare "$p" || return 11
  _oh_refs "$p"
}

# oh_trash <label> <path>: a removal that can be taken back.
function oh_trash() {
  local trash="${CCXP_TRASH_SH:-$_OH_DIR/../agent-pairing/scripts/trash.sh}"
  bash "$trash" --label "$1" "$2" >&2 && [[ ! -e "$2" ]]
}

function oh_remove_clone() {
  local aside=0 p why rc=0 one new
  [[ "${1:-}" == --aside ]] && { aside=1; shift; }
  [[ $# -gt 0 ]] || { echo "usage: only-here.sh remove-clone [--aside] <path>..." >&2; return 2; }
  for p in "$@"; do
    [[ "$p" != -* ]] || { echo "only-here.sh: unknown argument: $p (nothing removed)" >&2; return 2; }
  done
  for p in "$@"; do
    p="${p%/}"
    [[ -e "$p" ]] || { echo "already gone: $p"; continue; }
    one=0
    why="$(oh_clone "$p")" || one=$?
    if [[ "$one" == 0 ]]; then
      if oh_trash only-here-clone "$p"; then echo "removed $p (moved to the Trash)"
      else echo "kept $p: could not move it to the Trash"; rc=10; fi
      continue
    fi
    rc=10
    new="$p-kept-$(date +%Y%m%d-%H%M%S)"
    if [[ "$aside" == 1 && ! -e "$new" ]] && mv -- "$p" "$new"; then echo "moved aside $p -> $new: $why"
    else echo "kept $p: $why"; fi
  done
  return $rc
}

function oh_main() {
  local cmd="${1:-}" rc=0; shift || true
  case "$cmd" in
    remove-clone) oh_remove_clone "$@"; return $? ;;
    branch) [[ $# == 2 ]] && { oh_branch "$@" || rc=$?; } || rc=2 ;;
    worktree) [[ $# == 1 ]] && { oh_worktree "$@" || rc=$?; } || rc=2 ;;
    clone) [[ $# == 1 ]] && { oh_clone "$@" || rc=$?; } || rc=2 ;;
    *) rc=2 ;;
  esac
  case "$rc" in
    2) echo "usage: only-here.sh branch <repo> <branch> | worktree <path> | clone <path> | remove-clone [--aside] <path>..." >&2 ;;
    11) rc=10 ;;
  esac
  return "$rc"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -uo pipefail
  oh_main "$@"
fi
