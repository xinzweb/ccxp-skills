#!/usr/bin/env bash
# sync-and-prune-branches.sh [--repo DIR] [--skills-dir DIR]
#
# ccxp Phase 0 (Sync): fast-forwards the working repo and the shared skills
# repo to origin/main, then deletes local branches whose remote tracking ref
# is gone (PRs already merged + remote branch auto-deleted by
# `gh pr merge --delete-branch`) and that hold nothing only there
# (_worktree/only-here.sh); every other one stays, with a line saying why. Inlines the /cleanup-branches workflow so
# the cron-driven ccxp run stays self-contained — no nested skill dispatch.
#
# Operates on the git repo of the current working directory (or the one
# given with --repo) — never on the directory this script happens to live in,
# which may be a plugin cache with no .git. Does NOT touch sibling product repos —
# that's /drive Phase 1.5's job (just-in-time refresh of the target repo,
# gated on safety checks).
#
# If the worktree has uncommitted changes, or `git pull --ff-only` fails
# (diverged history), this exits non-zero without force-resetting — the
# caller is expected to report and decide, not silently override.
#
# Options:
#   --repo DIR         Working repo to sync and prune (default: the current
#                       working directory). Exits 1 if it is not a git repo.
#   --worktrees        After the branch prune, report stale worktrees (dry run,
#                       removes nothing; apply with `_repos/worktrees.sh sweep
#                       --apply`). Off by default: output is unchanged without it.
#   --skills-dir DIR   Path to the shared skills repo clone (default: this
#                       script's own containing repo — see below). When the
#                       default is not a git checkout (e.g. an installed
#                       plugin cache), the skills-repo refresh is skipped with
#                       a note; an explicit --skills-dir is always enforced.
set -euo pipefail

# resolved before any cd: the script may be run by a relative path
script_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Default: the shared ccxp-skills checkout containing this very script.
# This script physically lives at <ccxp-skills>/ccxp/scripts/, so two levels
# up from its own directory ($BASH_SOURCE) is always the repo root —
# regardless of $HOME, how this repo was installed (plain clone, plugin
# cache, cron box, interactive clone), or whether ~/.claude/skills exists or
# points somewhere unrelated (T20260925-159860).
skills_dir="$script_root"
skills_dir_explicit=0
worktrees=0
repo="."
while [ $# -gt 0 ]; do
  case "$1" in
    --skills-dir|--repo)
      [ $# -ge 2 ] || { echo "sync-and-prune-branches: $1 needs a value" >&2; exit 2; }
      if [ "$1" = "--repo" ]; then repo="$2"; else skills_dir="$2"; skills_dir_explicit=1; fi
      shift 2 ;;
    --worktrees) worktrees=1; shift ;;
    *) echo "sync-and-prune-branches: unknown argument: $1" >&2; exit 2 ;;
  esac
done

# Guard: the working repo must be a git work tree.
if [ "$(git -C "$repo" rev-parse --is-inside-work-tree 2>/dev/null)" != "true" ]; then
  echo "sync-and-prune-branches: '$(cd "$repo" 2>/dev/null && pwd || echo "$repo")' is not a git repo — run from the working repo's directory or pass --repo DIR." >&2
  exit 1
fi
# Absolutize an explicit relative --skills-dir against the caller's cwd before we cd.
if [ "$skills_dir_explicit" -eq 1 ] && [ -d "$skills_dir" ]; then
  skills_dir="$(cd "$skills_dir" && pwd)"
fi
cd "$repo"

# Guard: verify skills_dir looks like the ccxp-skills checkout before touching
# it with `git checkout`/`git pull` — fail loudly with a clear message instead
# of a confusing raw git error. A defaulted skills_dir with no .git (installed
# plugin cache) has nothing to refresh, so skip it rather than fail.
sync_skills=1
if [ "$skills_dir_explicit" -eq 0 ] && [ ! -e "$skills_dir/.git" ]; then
  echo "sync-and-prune-branches: '$skills_dir' is not a git checkout (installed plugin copy?) — skipping skills repo refresh."
  sync_skills=0
else
  skills_remote="$(git -C "$skills_dir" remote get-url origin 2>/dev/null || true)"
  if ! [[ "$skills_remote" =~ /ccxp-skills(\.git)?$ ]]; then
    echo "sync-and-prune-branches: '$skills_dir' doesn't look like the ccxp-skills checkout (origin remote: ${skills_remote:-<none/not a git repo>}) — pass --skills-dir explicitly." >&2
    exit 1
  fi
fi

# 1. Refresh the project repo: prune dead remote refs, fast-forward main
git fetch --prune --tags

# 1a. Guard (T20260813-406012): never leave a branch with unmerged work behind
# silently. Warn loudly (stdout, so it shows in the tick output) and carry on;
# the caller drains it with /pr address. `git cherry` is patch-id aware, so a
# rebase-merged branch whose commits already landed on main does not count.
leaving="$(git branch --show-current)"
if [ -n "$leaving" ] && [ "$leaving" != "main" ] \
   && git rev-parse -q --verify refs/remotes/origin/main >/dev/null; then
  unmerged="$(git cherry origin/main HEAD 2>/dev/null | grep -c '^+' || true)"
  if [ "${unmerged:-0}" -gt 0 ]; then
    open_pr="$(gh pr list --head "$leaving" --state open --json number,url \
      --jq '.[0] | select(.) | "#\(.number) \(.url)"' 2>/dev/null || true)"
    # Only a merged PR whose head is exactly our HEAD proves the work landed
    # (a reused branch name with new commits must still warn).
    merged_pr="$(gh pr list --head "$leaving" --state merged --json headRefOid \
      --jq '.[].headRefOid' 2>/dev/null | grep -Fx "$(git rev-parse HEAD)" || true)"
    unpushed="$unmerged"
    if git rev-parse -q --verify "refs/remotes/origin/$leaving" >/dev/null; then
      unpushed="$(git rev-list --count "origin/$leaving..HEAD" 2>/dev/null || echo 0)"
    fi
    if [ -n "$open_pr" ]; then
      echo "Phase 0: WARNING: leaving branch '$leaving' with $unmerged commit(s) not on main; its open PR ${open_pr} is NOT merged. Drain it with /pr address ${open_pr%% *}."
    elif [ -n "$merged_pr" ]; then
      :  # squash/rebase-merged PR: the work is on main
    elif [ "$unpushed" -gt 0 ]; then
      echo "Phase 0: WARNING: leaving branch '$leaving' with $unpushed unpushed commit(s) not on main (no open PR found). The branch stays local; push and open a PR or the work is stranded."
    else
      echo "Phase 0: WARNING: leaving branch '$leaving' with $unmerged commit(s) not on main and no open or merged PR found (or gh unavailable); confirm that work is not stranded."
    fi
  fi
fi

git checkout main
git pull --ff-only

# 2. Refresh the shared skills repo (same pattern)
if [ "$sync_skills" -eq 1 ]; then
  git -C "$skills_dir" fetch --prune --tags
  git -C "$skills_dir" checkout main
  git -C "$skills_dir" pull --ff-only
fi

# 3. Delete local branches whose remote tracking ref is gone, unless one holds work found nowhere else
# shellcheck source=_worktree/only-here.sh
source "$script_root/_worktree/only-here.sh"
CURRENT=$(git branch --show-current)
DEFAULT=$(git remote show origin 2>/dev/null | sed -n 's/.*HEAD branch: //p')
STALE=$(git for-each-ref --format='%(refname:short) %(upstream:track)' refs/heads \
  | awk '$2 == "[gone]" {print $1}' \
  | grep -Fxv "${DEFAULT:-main}" | grep -Fxv "${CURRENT:-main}" || true)
if [ -n "$STALE" ]; then
  # $repo is the cwd since the cd above
  oh_delete_gone . "$STALE"
  if [ "$OH_DELETED" = 1 ]; then echo "Phase 0: deleted 1 stale local branch."
  else echo "Phase 0: deleted $OH_DELETED stale local branches."; fi
else
  echo "Phase 0: no stale local branches to delete."
fi

# 4. Opt-in: report stale worktrees (dry run; the sweep never removes without --apply)
if [ "$worktrees" -eq 1 ]; then
  bash "$script_root/_repos/worktrees.sh" sweep --repo . || true
fi
