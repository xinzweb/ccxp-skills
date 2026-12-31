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
#              has are never in the PR. Refuses (exit 4, nothing changed) when the branch
#              already checked out holds commits that no other branch has, or when a file
#              changed here also differs between HEAD and origin/<base>
#   --message  commit message; a Co-Authored-By trailer is the caller's job
#   Only the listed paths are staged (scope discipline: nothing else in the
#   working tree is touched). Exits 3 without side effects when none of them
#   has changes (nothing to land). Before the push, `gcpr-prep.sh prepush`
#   checks the commits, the title and the body for secrets and deny-listed
#   names: on any finding it exits 5 and nothing is pushed (the commit stays).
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
  local others current elsewhere rebuild=1
  current="$(git rev-parse --abbrev-ref HEAD)"
  if [[ "$current" == "$branch" ]]; then
    others="$(git log --oneline "origin/$base..HEAD")"
    if [[ -z "$others" ]]; then
      rebuild=0
    else
      # made from another branch that still holds these commits: rebuild it from the base
      elsewhere="$(git for-each-ref --contains HEAD --format='%(refname)' refs/heads refs/remotes | grep -v -x "refs/heads/$branch" || true)"
      [[ -n "$elsewhere" ]] \
        || { printf 'land.sh: %s holds commits that are not on origin/%s; nothing was done:\n%s\n' "$branch" "$base" "$others" >&2; return 4; }
    fi
  fi
  if [[ "$rebuild" == 1 ]]; then
    # a checkout would silently undo a removal, or keep an edit made to an older version
    others="$(git log --oneline "origin/$base..HEAD" -- "$@")"
    [[ -z "$others" ]] \
      || { printf 'land.sh: the listed paths have commits that are not on origin/%s; nothing was done:\n%s\n' "$base" "$others" >&2; return 4; }
    # only what was changed here: a listed folder may hold files others have changed since
    local changed
    while IFS= read -r -d '' changed <&3; do
      git diff --quiet HEAD "origin/$base" -- ":(top,literal)$changed" \
        || { echo "land.sh: $changed also differs on origin/$base: update this clone, redo the change, retry" >&2; return 4; }
    done 3< <(git diff -z --name-only --no-renames HEAD -- "$@"; git ls-files -z --full-name -o --exclude-standard -- "$@")
    local how=-b
    [[ "$current" != "$branch" ]] || how=-B
    git checkout -q --no-track "$how" "$branch" "origin/$base" \
      || { echo "land.sh: cannot branch from origin/$base (see above): update this clone, redo the change, retry" >&2; return 4; }
  fi
  # read before the commit: a run that cannot read its own text leaves nothing behind
  local text report
  text="$(mktemp)" || { echo "land.sh: no temp file: nothing was pushed" >&2; return 5; }
  { printf '%s\n%s\n' "$title" "$body"; [[ -z "$body_file" ]] || cat "$body_file"; } >"$text" \
    || { echo "land.sh: cannot read the PR body: nothing was pushed" >&2; unlink "$text"; return 5; }
  git add -- "$@"
  git commit -q -m "$message" -- "$@"

  # title and body are published too: gate them with the commits (shown only when it blocks)

  if ! report="$(bash "$dir/../gcpr/scripts/gcpr-prep.sh" prepush --base "$base" --message-file "$text" 2>&1)"; then
    unlink "$text"
    # undo this run's commit (the changes stay), so that the same call works once the finding is mended
    git reset -q --soft HEAD~1 # --soft: the index is not touched, staged work of other paths stays
    printf '%s\nland.sh: nothing was pushed or committed; the changes stay on %s. Mend the finding and run it again\n' \
      "$report" "$branch" >&2
    return 5
  fi
  unlink "$text"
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
