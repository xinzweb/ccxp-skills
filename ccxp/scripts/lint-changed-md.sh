#!/usr/bin/env bash
# ccxp/scripts/lint-changed-md.sh — the changed-markdown lint guard (ccxp step 1.3b,
# reclaim-sweep-pr.sh).
#
# Lists the markdown files `git status` reports as changed (modified, added, untracked,
# the new path of a rename; deleted entries are skipped) and runs the check-only
# `_docs/lint-docs.sh` on exactly those files, each as its own argument. Check-only and
# never blocks: a violation prints `::warning::...` on stderr and the script still exits 0
# (the PR's Markdown Lint check is the authoritative gate). No changed markdown: no output.
# Run from the repo root (git status paths are root-relative).
#
# Usage: lint-changed-md.sh [-- <pathspec>...]
#   -- <pathspec>...   limit the `git status` scan (e.g. -- 'dev/TODO/*.md')
# Env:   SKILLS_ROOT    root holding _docs/lint-docs.sh (default: this script's plugin root)
# Exit:  0 ok (clean, nothing to lint, or issues reported as a warning), 2 usage,
#        3 not in a git work tree.
set -euo pipefail

_LCM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

function lint-changed-md() {
  local root="${SKILLS_ROOT:-$(cd "$_LCM_DIR/../.." && pwd)}"
  local -a pathspec=() files=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --) shift; pathspec=("$@"); break ;;
      -h|--help) sed -n '2,16p' "${BASH_SOURCE[0]}"; return 0 ;;
      *) echo "lint-changed-md: unknown argument: $1 (usage: [-- <pathspec>...])" >&2; return 2 ;;
    esac
  done
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || { echo "lint-changed-md: not inside a git work tree" >&2; return 3; }

  # -z: NUL-delimited records, so a path with a space or a quote needs no unquoting.
  # --untracked-files=all: list a new directory's files, not the bare `?? dir/` line.
  # A rename/copy entry is followed by a second record holding the old path.
  local rec xy path
  while IFS= read -r -d '' rec; do
    xy="${rec:0:2}"
    path="${rec:3}"
    case "$xy" in *R*|*C*) IFS= read -r -d '' _ || true ;; esac   # drop the old path
    case "$xy" in *D*) continue ;; esac                           # deleted: nothing to lint
    case "$path" in *.md) files+=("$path") ;; esac
  done < <(git status --porcelain -z --untracked-files=all ${pathspec[@]+-- "${pathspec[@]}"})

  [ "${#files[@]}" -gt 0 ] || return 0

  bash "$root/_docs/lint-docs.sh" "${files[@]}" >&2 \
    || echo "::warning::lint-docs: markdown issues remain — CI Markdown Lint will gate" >&2
  return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  lint-changed-md "$@"
fi
