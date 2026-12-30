#!/usr/bin/env bash
# _queue/queue-check.sh — dev/TODO/queue.md and the open task files must agree
# (T20261230-324379). Read-only; CI runs it (.github/workflows/repo-checks.yml).
#
#   queue-check.sh [--repo DIR] [--base REF]
#
# stale row  a queue.md row names a task with no file in dev/TODO
# no row     a task file in dev/TODO whose status is not Done has no row
#
# --base REF  compare with the merge base of REF and HEAD: only drift this branch
#             adds fails; drift already there is printed as a warning, so nobody's
#             PR turns red for somebody else's miss.
# The working tree is checked. A repo without dev/TODO/queue.md passes.
# Exit: 0 ok, 1 drift (stdout says what and the command that mends it),
#       2 usage, or REF/HEAD cannot be compared (never read as ok).
set -uo pipefail

QC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QC_SWEEP="$(cd "$QC_DIR/.." && pwd)/task/scripts/todo-sweep.sh"
QC_ID_RE='T[0-9]+-[0-9]+'

qc_usage() { echo "usage: queue-check.sh [--repo DIR] [--base REF]" >&2; exit 2; }

# qc_cat <rev|""> <path>: the file at <rev>, or in the working tree.
qc_cat() { if [ -n "$1" ]; then git show "$1:$2" 2>/dev/null; else cat "$2" 2>/dev/null; fi; }

# qc_files <rev|"">: the task files directly in dev/TODO.
qc_files() {
  # quotepath off: git's default quotes a non-ASCII name, which then matches no id
  if [ -n "$1" ]; then git -c core.quotepath=false ls-tree --name-only "$1" dev/TODO/ 2>/dev/null
  else local f; for f in dev/TODO/*.md; do [ -f "$f" ] && printf '%s\n' "$f"; done; fi
}

# qc_scan <rev|"">: one "kind<TAB>id<TAB>path" line per finding.
qc_scan() {
  local rev="$1" queue rows files f id status
  queue="$(qc_cat "$rev" dev/TODO/queue.md)" || return 0
  rows="$(printf '%s\n' "$queue" | sed -nE "s/^- \[($QC_ID_RE)\].*/\1/p")"
  files="$(qc_files "$rev")"
  for id in $rows; do
    printf '%s\n' "$files" | grep -qE "^dev/TODO/${id}([-.].*)?\.md$" || printf 'stale row\t%s\t-\n' "$id"
  done
  while IFS= read -r f; do
    id="$(printf '%s\n' "${f##*/}" | grep -oE "^$QC_ID_RE")" || continue
    printf '%s\n' "$rows" | grep -qx "$id" && continue
    status="$(qc_cat "$rev" "$f" | awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} /^status:/{print $2; exit}' | tr -d "\"'\r")"
    [ "$status" = Done ] || printf 'no row\t%s\t%s\n' "$id" "$f"
  done <<<"$files"
}

qc_say() { # <prefix> <kind> <id> <path>
  case "$2" in
    "stale row") printf '%s stale row: %s has a row in dev/TODO/queue.md and no file in dev/TODO\n' "$1" "$3" ;;
    *)           printf '%s no row: %s is open (%s) and has no row in dev/TODO/queue.md\n' "$1" "$3" "$4" ;;
  esac
}

queue-check() {
  local repo="." base="" rev="" mb="" now before="" kind id path fails=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo) [ $# -ge 2 ] || qc_usage; repo="$2"; shift 2 ;;
      --base) [ $# -ge 2 ] && [ -n "$2" ] || qc_usage; base="$2"; shift 2 ;;
      *) qc_usage ;;
    esac
  done
  cd "$repo" 2>/dev/null || { echo "queue-check.sh: no such directory: $repo" >&2; return 2; }
  repo="$(pwd)"
  [ -f dev/TODO/queue.md ] || { echo "queue-check: no dev/TODO/queue.md, nothing to check"; return 0; }
  if [ -n "$base" ]; then
    mb="$(git merge-base "$base" HEAD 2>/dev/null)" \
      || { echo "queue-check.sh: cannot compare HEAD with '$base' (unknown ref, or a shallow clone: fetch more history)" >&2; return 2; }
    before="$(qc_scan "$mb" | cut -f1,2)"
  fi
  now="$(qc_scan "$rev")"
  while IFS=$'\t' read -r kind id path; do
    [ -n "$kind" ] || continue
    if [ -n "$base" ] && printf '%s\n' "$before" | grep -qxF "$kind"$'\t'"$id"; then
      qc_say "warning (already on the base):" "$kind" "$id" "$path"
    else
      qc_say "FAIL" "$kind" "$id" "$path"; fails=$((fails+1))
    fi
  done <<<"$now"
  if [ -n "$now" ]; then
    # phase 1 of the sweep adds the missing rows and removes the stale ones; it never reorders.
    printf 'Mend: bash %q apply --phase 1 --root %q\n' "$QC_SWEEP" "$repo"
    echo "Then commit dev/TODO/queue.md."
  fi
  [ "$fails" = 0 ]
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  queue-check "$@"
fi
