#!/usr/bin/env bash
# ipm/scripts/ipm-carry.sh — /ipm steps 1 and 1.5 as a deterministic read.
#
# Prints, from the working repo's dev/TODO/*.md and the newest committed IPM file:
#   carry<TAB><id><TAB><status><TAB><est><TAB><claimed_by><TAB><title>
#       in-flight work: status `In Progress`/`Review`, or any non-empty `claimed_by:`
#   carry-total<TAB><count><TAB><points>
#       how many carry-overs, and the sum of their numeric `estimation:` values
#   candidate<TAB><id><TAB><status><TAB><est><TAB><prior cut reason><TAB><title>
#       a task listed under the previous IPM's `## Considered but cut` that is still in
#       dev/TODO/ and is not already a carry-over (those win). Not auto-committed.
# Read-only; no judgment (accept or re-cut stays in /ipm step 4).
#
# Usage: ipm-carry.sh [--todo-dir dev/TODO] [--journal-dir dev/JOURNAL]
set -euo pipefail

_IPM_CARRY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

function _ipm_carry_fm() {
  local file="$1" field="$2"
  awk -v f="$field" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && $0 ~ "^"f":" { sub("^"f":[ ]?", ""); print; exit }
  ' "$file" | sed -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/"
}

function _ipm_carry_title() {
  sed -n 's/^# //p' "$1" | head -1 | sed -E 's/^T[0-9]{8}-[0-9]{6}:[[:space:]]*//'
}

# Cut-table rows of one IPM file: <id><TAB><reason>, in file order.
function _ipm_carry_cuts() {
  local ipm="$1"
  awk '
    /^## / { in_cut = ($0 ~ /^## Considered but cut/); next }
    in_cut && /^\|/ {
      n = split($0, c, "|")
      if (match(c[2], /T[0-9]{8}-[0-9]{6}/)) {
        id = substr(c[2], RSTART, RLENGTH)
        r = c[3]; gsub(/^[ \t]+|[ \t]+$/, "", r)
        print id "\t" r
      }
    }
  ' "$ipm"
}

function ipm-carry() {
  local todo="dev/TODO" journal="dev/JOURNAL"
  while [ $# -gt 0 ]; do
    case "$1" in
      --todo-dir) todo="${2:?--todo-dir needs a value}"; shift 2 ;;
      --journal-dir) journal="${2:?--journal-dir needs a value}"; shift 2 ;;
      -h|--help) sed -n '2,15p' "${BASH_SOURCE[0]}"; return 0 ;;
      *) echo "ipm-carry: unknown argument: $1" >&2; return 2 ;;
    esac
  done

  local f id status est claimed count=0 points=0 carried=" "
  for f in "$todo"/T[0-9]*.md; do
    [ -e "$f" ] || continue
    status="$(_ipm_carry_fm "$f" status)"
    claimed="$(_ipm_carry_fm "$f" claimed_by)"
    case "$status" in
      "In Progress"|"Review") ;;
      *) [ -n "$claimed" ] || continue ;;
    esac
    id="$(basename "$f" | grep -oE '^T[0-9]{8}-[0-9]{6}')"
    est="$(_ipm_carry_fm "$f" estimation)"
    printf 'carry\t%s\t%s\t%s\t%s\t%s\n' "$id" "$status" "$est" "$claimed" "$(_ipm_carry_title "$f")"
    carried="$carried$id "
    count=$((count + 1))
    [[ "$est" =~ ^[0-9]+$ ]] && points=$((points + est))
  done
  printf 'carry-total\t%s\t%s\n' "$count" "$points"

  local prev cid reason tf
  prev="$(bash "$_IPM_CARRY_DIR/../../_ipm/current.sh" "$journal")"
  [ -n "$prev" ] || return 0
  while IFS=$'\t' read -r cid reason; do
    [[ "$carried" == *" $cid "* ]] && continue
    tf="$(ls "$todo/$cid"-*.md 2>/dev/null | head -1 || true)"
    [ -n "$tf" ] || continue
    carried="$carried$cid "
    printf 'candidate\t%s\t%s\t%s\t%s\t%s\n' "$cid" "$(_ipm_carry_fm "$tf" status)" \
      "$(_ipm_carry_fm "$tf" estimation)" "$reason" "$(_ipm_carry_title "$tf")"
  done < <(_ipm_carry_cuts "$prev")
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ipm-carry "$@"
fi
