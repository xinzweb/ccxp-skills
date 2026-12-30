#!/usr/bin/env bash
# close-move.sh <task-id> [--date YYYY-MM-DD] — /drive Phase 4 / Phase 7 close mechanics.
#
# In order, from the repo toplevel (the order is the point: see the guard below):
#   1. task_claim.sh release <id> Done   status: Done AND claimed_by cleared together
#   2. git mv dev/TODO/<id>-*.md dev/JOURNAL/<date>-<id>-*.md
#   3. git add the moved file          (git mv staged the HEAD blob; the Done edit made
#                                       in step 1 would otherwise stay unstaged, and the
#                                       commit would be a bare 100% rename)
#   4. the task's row out of dev/TODO/queue.md, staged with the move (also on a second run, when a row
#      was left behind)
#   5. _taskid/epic-links.sh sync, then git add dev/EPICS   (when the directory exists)
#
# stdout: the journal path (one line). Idempotent: when the task is already in
# dev/JOURNAL and not in dev/TODO it prints that path and changes nothing but a leftover queue row.
# Exit 0 ok, 2 usage, 3 not a git repository or the task file is nowhere, 4 a step failed.
# Judgment stays with the caller: write the `## Closed (YYYY-MM-DD)` and `## Skills
# invoked` sections AFTER this, then `git add <journal-path>` again, and run
# verify-close.sh <id> before pushing.

set -uo pipefail

usage() { echo "usage: close-move.sh <task-id> [--date YYYY-MM-DD]" >&2; exit 2; }

id="" date_s=""
while [ $# -gt 0 ]; do
  case "$1" in
    --date) [ $# -ge 2 ] || usage; date_s="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$id" ] || usage; id="$1"; shift ;;
  esac
done
[ -n "$id" ] || usage
[[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || { echo "close-move.sh: not a task id: $id" >&2; exit 2; }
[ -n "$date_s" ] || date_s="$(date +%F)"
[[ "$date_s" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "close-move.sh: bad --date: $date_s" >&2; exit 2; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "close-move.sh: not a git repository" >&2; exit 3; }
cd "$root" || exit 3

# Exact-id match, as in verify-close.sh: T20000101 never claims T20000101-000001's files.
file_id() {
  local b="${1##*/}"
  b="$(printf '%s' "$b" | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//')"
  printf '%s\n' "$b" | sed -nE \
    -e 's/^(T[0-9]{8}-[0-9]{6})([-.].*)$/\1/p;t' \
    -e 's/^(T[0-9]+)([-.].*)$/\1/p'
}
find_one() { # <dir> — the single .md under it whose file id is exactly $id
  local p out=()
  for p in "$1"/*.md; do
    [ -f "$p" ] || continue
    [ "$(file_id "$p")" = "$id" ] && out+=("$p")
  done
  [ "${#out[@]}" -le 1 ] || { echo "close-move.sh: ${#out[@]} files in $1 match $id" >&2; return 2; }
  [ "${#out[@]}" -eq 1 ] && printf '%s\n' "${out[0]}"
  return 0
}

# shellcheck source=../../_queue/queue.sh
source "$here/../../_queue/queue.sh"
set +e   # queue.sh turns errexit on; this script checks each step itself

strike_row() { # the row leaves the queue in the same commit as the move
  local queue=dev/TODO/queue.md
  q_has "$queue" "$id" || return 0
  q_remove "$queue" "$id" || return 1
  ! git ls-files --error-unmatch "$queue" >/dev/null 2>&1 || git add "$queue"
}

todo="$(find_one dev/TODO)" || exit 4
journal="$(find_one dev/JOURNAL)" || exit 4
if [ -z "$todo" ]; then
  if [ -n "$journal" ]; then
    strike_row || { echo "close-move.sh: cannot update dev/TODO/queue.md" >&2; exit 4; }
    echo "$journal"; exit 0
  fi
  echo "close-move.sh: no task file for $id in dev/TODO or dev/JOURNAL" >&2
  exit 3
fi
[ -z "$journal" ] || { echo "close-move.sh: $id is in dev/TODO and dev/JOURNAL ($journal)" >&2; exit 4; }

claim="${TASK_CLAIM_SH:-$here/../../_session/task_claim.sh}"
bash "$claim" release "$id" Done >&2 || { echo "close-move.sh: task_claim.sh release failed" >&2; exit 4; }

dest="dev/JOURNAL/${date_s}-${todo##*/}"
mkdir -p dev/JOURNAL
git mv "$todo" "$dest" || { echo "close-move.sh: git mv failed" >&2; exit 4; }
git add "$dest" || exit 4
strike_row || { echo "close-move.sh: cannot update dev/TODO/queue.md" >&2; exit 4; }

if [ -d "${EPIC_LINKS_DIR:-dev/EPICS}" ]; then
  bash "$here/../../_taskid/epic-links.sh" sync >&2 || { echo "close-move.sh: epic-links sync failed" >&2; exit 4; }
  git add "${EPIC_LINKS_DIR:-dev/EPICS}" || exit 4
fi
echo "$dest"
