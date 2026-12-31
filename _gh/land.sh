#!/usr/bin/env bash
# _gh/land.sh — the shared "land these paths as a PR" step: (branch) -> add ->
# commit -> push -> gh pr create. Used by /task stage, /task top, /task bottom and anything
# else that lands a small bookkeeping change. Prints the new PR's URL on stdout;
# driving it to merge stays with /pr address.
#
# Usage:
#   bash land.sh --branch <name> --message <commit-msg> --title <pr-title> \
#                [--body <text> | --body-file <file>] [--base main] -- <path>...
#
#   --branch   created from the fetched origin/<base>, so commits only the current HEAD
#              has are never in the PR; a branch already checked out must hold none
#              of its own. Refuses (exit 4, nothing changed) when that is not so, or
#              when a listed file here is not the one on origin/<base> plus your edit
#   --message  commit message; a Co-Authored-By trailer is the caller's job
#   Only the listed paths are staged (scope discipline: nothing else in the
#   working tree is touched). Exits 3 without side effects when none of them
#   has changes (nothing to land).
# Env: LAND_GIT / LAND_GH override the git / gh commands (default: bare git / gh;
# the ccxp-gh links pick the right account for the repo).
set -euo pipefail

function land() {
  local dir branch="" message="" title="" body="" body_file="" base="main"
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local git_cmd="${LAND_GIT:-git}" gh_cmd="${LAND_GH:-gh}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --branch) branch="$2"; shift 2 ;;
      --message) message="$2"; shift 2 ;;
      --title) title="$2"; shift 2 ;;
      --body) body="$2"; shift 2 ;;
      --body-file) body_file="$2"; shift 2 ;;
      --base) base="$2"; shift 2 ;;
      --) shift; break ;;
      *) echo "land.sh: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  [[ -n "$branch" && -n "$message" && -n "$title" && $# -gt 0 ]] \
    || { echo "land.sh: --branch, --message, --title and at least one path are required" >&2; return 2; }

  # Nothing to land -> exit 3 before creating a branch.
  if [[ -z "$(git status --porcelain -- "$@")" ]]; then
    echo "land.sh: no changes in the given paths — nothing to land" >&2
    return 3
  fi

  $git_cmd fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" >&2 \
    || { echo "land.sh: cannot fetch origin/$base: nothing was done" >&2; return 4; }
  local others
  if [[ "$(git rev-parse --abbrev-ref HEAD)" == "$branch" ]]; then
    others="$(git log --oneline "origin/$base..HEAD")"
    [[ -z "$others" ]] \
      || { printf 'land.sh: %s holds commits that are not on origin/%s; nothing was done:\n%s\n' "$branch" "$base" "$others" >&2; return 4; }
  else
    others="$(git log --oneline "origin/$base..HEAD" -- "$@")"
    [[ -z "$others" ]] \
      || { printf 'land.sh: the listed paths have commits that are not on origin/%s; nothing was done:\n%s\n' "$base" "$others" >&2; return 4; }
    git checkout -q --no-track -b "$branch" "origin/$base" \
      || { echo "land.sh: cannot branch from origin/$base (see above): update this clone, redo the change, retry" >&2; return 4; }
  fi
  git add -- "$@"
  git commit -q -m "$message" -- "$@"
  $git_cmd push -q -u origin "$branch" >&2

  if [[ -n "$body_file" ]]; then
    $gh_cmd pr create --base "$base" --head "$branch" --title "$title" --body-file "$body_file"
  else
    $gh_cmd pr create --base "$base" --head "$branch" --title "$title" --body "$body"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  land "$@"
fi
