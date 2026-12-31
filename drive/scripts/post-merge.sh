#!/usr/bin/env bash
# post-merge.sh — after a merge, get this working tree onto the merged default branch (T20261230-160769).
# `git checkout main && git pull` fails in a linked worktree while the clone has main checked out,
# and every isolated /drive step runs in one. Run it from the working tree the next step uses:
#   fetch --prune; then, when no other working tree has the default branch checked out, switch to it and
#   fast-forward; otherwise detach at origin/<default> (the other working tree is never written to;
#   scripts that measure against the default branch read origin/<default>).
# stdout: one line, `on <branch> <sha>` or `detached origin/<branch> <sha>`.
# Exit: 0 ok | 2 usage | 3 not a git repository or no origin default branch | 4 fetch, switch or
# fast-forward failed (uncommitted changes in the way, a diverged local branch).
set -uo pipefail

[ "$#" -eq 0 ] || { echo "usage: post-merge.sh" >&2; exit 2; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "post-merge.sh: not a git repository" >&2; exit 3; }
git fetch -q --prune origin || { echo "post-merge.sh: git fetch failed" >&2; exit 4; }
def="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)"
def="${def#origin/}"
[ -n "$def" ] || def=main
git rev-parse -q --verify "refs/remotes/origin/$def" >/dev/null || { echo "post-merge.sh: no origin/$def" >&2; exit 3; }

here="$(git rev-parse --show-toplevel)" || exit 3
holder="$(git worktree list --porcelain | awk -v b="branch refs/heads/$def" '/^worktree /{w=substr($0,10)} $0==b{print w; exit}')"
if [ -z "$holder" ] || [ "$holder" = "$here" ]; then
  git switch -q "$def" || { echo "post-merge.sh: cannot switch to $def" >&2; exit 4; }
  git merge -q --ff-only "origin/$def" || { echo "post-merge.sh: $def cannot fast-forward to origin/$def" >&2; exit 4; }
  echo "on $def $(git rev-parse --short HEAD)"
else
  git switch -q --detach "origin/$def" || { echo "post-merge.sh: cannot switch to origin/$def" >&2; exit 4; }
  echo "detached origin/$def $(git rev-parse --short HEAD)"
fi
