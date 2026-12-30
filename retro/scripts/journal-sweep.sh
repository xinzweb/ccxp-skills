#!/usr/bin/env bash
# retro/scripts/journal-sweep.sh — /retro Phase 2b steps 1-3 (the move half).
#
# Moves every dev/TODO/T*.md whose frontmatter `status:` leading token is Done to
# dev/JOURNAL/<closed-date>-<file> (closed date = the `## Closed (YYYY-MM-DD)` heading,
# else today), takes its row out of <todo-dir>/queue.md (staged), then syncs epic member links and runs the check-only doc-lint guard on
# exactly the moved files. Creates and switches to `retro/<date>-journal-sweep` only when
# there is something to move (zero candidates: no branch, no output, exit 0).
# Does not commit, push or open the PR (the caller does, from the output).
#
# stdout, one line per moved task:  swept<TAB><id-slug><TAB><dest path>
# Exit: 0 ok (including nothing to sweep), 2 usage, 3 not in a git work tree.
#
# Usage: journal-sweep.sh [--date YYYY-MM-DD] [--todo-dir dev/TODO] [--journal-dir dev/JOURNAL]
set -euo pipefail

_JS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_JS_ROOT="$(cd "$_JS_DIR/../.." && pwd)"
# shellcheck source=../../_queue/queue.sh
source "$_JS_ROOT/_queue/queue.sh"

function journal-sweep() {
  local date_str todo="dev/TODO" journal="dev/JOURNAL"
  date_str="$(date +%F)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --date) date_str="${2:?--date needs a value}"; shift 2 ;;
      --todo-dir) todo="${2:?--todo-dir needs a value}"; shift 2 ;;
      --journal-dir) journal="${2:?--journal-dir needs a value}"; shift 2 ;;
      -h|--help) sed -n '2,15p' "${BASH_SOURCE[0]}"; return 0 ;;
      *) echo "journal-sweep: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || { echo "journal-sweep: not inside a git work tree" >&2; return 3; }

  local f status closed dest id branched=0
  local -a swept_paths=()
  for f in "$todo"/T*.md; do
    [ -e "$f" ] || continue
    status=$(awk -F': ' '/^status:/ {print $2; exit}' "$f")
    status=${status%% *}   # leading token only: some files append narration after Done
    [ "$status" = "Done" ] || continue
    if [ "$branched" -eq 0 ]; then
      git checkout -q -b "retro/${date_str}-journal-sweep"
      branched=1
    fi
    closed=$(awk '/^## Closed/ {gsub(/[()]/, ""); print $3; exit}' "$f")
    dest="$journal/${closed:-$date_str}-$(basename "$f")"
    git mv "$f" "$dest"
    swept_paths+=("$dest")
    id="$(basename "$f" | grep -oE '^T[0-9]+-[0-9]+' || true)"
    if [ -n "$id" ] && q_has "$todo/queue.md" "$id"; then
      q_remove "$todo/queue.md" "$id"   # the row leaves the queue in the same commit
      ! git ls-files --error-unmatch "$todo/queue.md" >/dev/null 2>&1 || git add "$todo/queue.md"
    fi
    printf 'swept\t%s\t%s\n' "$(basename "$f" .md)" "$dest"
  done

  [ "${#swept_paths[@]}" -gt 0 ] || return 0

  # Epic member links follow the moved files (no-op without epics).
  bash "$_JS_ROOT/_taskid/epic-links.sh" sync >&2 && { [ ! -d dev/EPICS ] || git add dev/EPICS; }
  # Doc-lint guard scoped to the moved files; check-only, never blocks.
  bash "$_JS_ROOT/_docs/lint-docs.sh" "${swept_paths[@]}" >&2 \
    || echo "::warning::lint-docs: markdown issues remain — CI Markdown Lint will gate" >&2
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  journal-sweep "$@"
fi
