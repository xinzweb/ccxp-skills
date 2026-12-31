#!/usr/bin/env bash
# cleanup-branch.sh — deterministic branch hygiene sweep for the /pr cleanup skill.
#
# Usage:
#   cleanup-branch.sh                  # PR-verified sweep, all local branches (§1)
#   cleanup-branch.sh <branch>         # PR-verified sweep, scoped to one branch (§1)
#   cleanup-branch.sh prune            # delete branches whose upstream is [gone] (§2)
#   cleanup-branch.sh prune --dry-run  # list what §2 would delete, no deletion
#   cleanup-branch.sh worktrees [--apply]  # stale-worktree sweep (§3): dry run unless --apply
#
# Prints a tab-separated report to stdout. Exits non-zero only on conditions
# that need a human/agent decision (e.g. checkout blocked by local changes) —
# those cases print to stderr and must NOT be worked around automatically
# (no stash, no discard). An unknown argument exits 2 before anything is done.
#
# Nothing is deleted that exists nowhere else (_worktree/only-here.sh): a branch
# that holds such work, or about which that cannot be told, stays with a line.

set -euo pipefail

GH_SCRIPT="${GH_SCRIPT:-gh}"

# shellcheck source=_worktree/only-here.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../_worktree/only-here.sh"

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }
usage() { printf 'ERROR: unknown argument: %s (nothing was done)\n' "$1" >&2; exit 2; }

default_branch() {
  local d
  d="$(git remote show origin | sed -n 's/.*HEAD branch: //p')"
  [ -n "$d" ] && [ "$d" != "(unknown)" ] || die "could not determine default branch from origin"
  printf '%s\n' "$d"
}

run_prune() {
  local dry_run="${1:-}"
  local default current stale

  default="$(default_branch)"

  git fetch --prune

  current="$(git branch --show-current)"
  stale="$(git for-each-ref --format='%(refname:short) %(upstream:track)' refs/heads \
    | awk '$2 == "[gone]" {print $1}' \
    | grep -Fxv "$default" | grep -Fxv "$current" || true)"

  if [ -z "$stale" ]; then
    echo "No stale branches to delete."
    return 0
  fi

  oh_delete_gone . "$stale" "$dry_run"

  if [ "$dry_run" = "--dry-run" ]; then
    if [ -n "$OH_DUE" ]; then
      echo "Would delete (upstream gone):"
      printf '%s' "$OH_DUE"
    fi
    echo "Count: $(printf '%s' "$OH_DUE" | grep -c . || true)"
    return 0
  fi

  echo "Deleted: $OH_DELETED stale branch(es) (upstream gone)."
}

run_pr_verified() {
  local target="${1:-}"
  local default candidates b res num url held why rc gh_err

  if [ -n "$target" ] && ! git show-ref -q --verify "refs/heads/$target"; then
    usage "$target (no such local branch)"
  fi

  default="$(default_branch)"
  if ! git checkout "$default" 2>/tmp/cleanup-branch-checkout-err; then
    cat /tmp/cleanup-branch-checkout-err >&2
    die "git checkout $default failed — likely uncommitted changes. Stop; do not stash or discard."
  fi
  git pull --ff-only
  git fetch --prune

  if [ -n "$target" ]; then
    candidates="$target"
  else
    candidates="$(git branch --format='%(refname:short)' | grep -Fxv "$default" || true)"
  fi

  if [ -z "$candidates" ]; then
    echo "no feature branches to clean up"
    return 0
  fi

  _oh_prepare . >/dev/null || die "cannot fetch origin: nothing deleted"

  gh_err="$(mktemp)"
  printf 'BRANCH\tSTATUS\tPR\n'
  while IFS= read -r b <&7; do
    [ -n "$b" ] || continue
    [ "$b" != "$default" ] || continue
    # the answer of gh is read, never assumed: a failed call stops the sweep
    if ! res="$("$GH_SCRIPT" pr list --head "$b" --state merged --json number,url,headRefOid 2>"$gh_err")" \
      || ! res="$(jq -r '.[0] | select(.) | "\(.number) \(.url)"' <<<"$res" 2>>"$gh_err")"; then
      cat "$gh_err" >&2
      command rm -f "$gh_err"
      die "gh could not list the merged pull requests of $b: it and the rest are kept"
    fi
    if [ -z "$res" ]; then
      printf '%s\tskipped: no merged PR\t\n' "$b"
      continue
    fi
    num="${res%% *}"
    url="${res#* }"
    held="$(oh_held . "$b")"
    if [ -n "$held" ]; then
      printf '%s\tkept: checked out in %s\t#%s %s\n' "$b" "$held" "$num" "$url"
      continue
    fi
    rc=0
    why="$(oh_branch . "$b")" || rc=$?
    if [ "$rc" -ne 0 ]; then
      printf '%s\tSKIPPED: %s — needs human review\t#%s %s\n' "$b" "$why" "$num" "$url"
    elif git branch -d "$b" >/dev/null 2>&1; then
      printf '%s\tdeleted\t#%s %s\n' "$b" "$num" "$url"
    elif git branch -D "$b" >/dev/null 2>&1; then
      # -d refuses after a squash or rebase merge; the check above showed nothing is only here
      printf '%s\tdeleted (force, rebased/squash merge)\t#%s %s\n' "$b" "$num" "$url"
    else
      printf '%s\tERROR: could not delete\t#%s %s\n' "$b" "$num" "$url"
    fi
  done 7<<<"$candidates"
  command rm -f "$gh_err"

  echo
  echo "Current branch: $default"
  git log -1 --oneline "$default"
}

main() {
  if [ "${1:-}" = "worktrees" ]; then
    shift
    exec bash "$(dirname "${BASH_SOURCE[0]}")/../../_repos/worktrees.sh" sweep "$@"
  elif [ "${1:-}" = "prune" ]; then
    shift
    [ $# -le 1 ] || usage "$2"
    case "${1:-}" in ''|--dry-run) ;; *) usage "$1" ;; esac
    run_prune "${1:-}"
  else
    [ $# -le 1 ] || usage "$2"
    case "${1:-}" in -*) usage "$1" ;; esac
    run_pr_verified "${1:-}"
  fi
}

main "$@"
