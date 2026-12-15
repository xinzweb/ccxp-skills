#!/usr/bin/env bash
# ipm/scripts/ipm-eligible.sh — /ipm step 2's cron-mode eligibility filter as a pure predicate.
#
# For each task file given, prints one tab-separated line:
#   eligible<TAB><id><TAB><reason>
#   excluded<TAB><id><TAB><reason>
#   missing<TAB><path>                  (no such file; exit 3 at the end)
# `<id>` is the T<8 digits>-<6 digits> prefix of the file name.
#
# Eligible when the frontmatter says either:
#   - `status: Design` with a non-empty `estimation:`, or
#   - `status: Open`, `source:` beginning "Retro", a non-empty `estimation:`, and no
#     `Category: quality` text anywhere in the file (a quality item still needs a design pass).
# Every other task is excluded. The script does not read CCXP_CRON_MODE: /ipm applies the
# filter only when that is 1, and skips it in interactive runs.
#
# Usage: ipm-eligible.sh <task-file>...
set -euo pipefail

function _ipm_eligible_fm() {
  local file="$1" field="$2"
  awk -v f="$field" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && $0 ~ "^"f":" { sub("^"f":[ ]?", ""); print; exit }
  ' "$file" | sed -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/"
}

# Print "<verdict><TAB><reason>" for one existing task file.
function _ipm_eligible_verdict() {
  local file="$1" status est source
  status="$(_ipm_eligible_fm "$file" status)"
  est="$(_ipm_eligible_fm "$file" estimation)"
  source="$(_ipm_eligible_fm "$file" source)"
  case "$status" in
    Design)
      if [ -n "$est" ]; then printf 'eligible\tDesign with estimation\n'
      else printf 'excluded\tDesign without estimation\n'; fi ;;
    Open)
      if [[ "$source" != Retro* ]]; then printf 'excluded\tOpen, source is not Retro\n'
      elif [ -z "$est" ]; then printf 'excluded\tOpen Retro task without estimation\n'
      elif grep -q 'Category: quality' "$file"; then printf 'excluded\tOpen Retro task tagged Category: quality\n'
      else printf 'eligible\tOpen Retro task with estimation\n'; fi ;;
    *) printf 'excluded\tstatus %s\n' "${status:-unset}" ;;
  esac
}

function ipm-eligible() {
  case "${1:-}" in
    -h|--help) sed -n '2,17p' "${BASH_SOURCE[0]}"; return 0 ;;
  esac
  [ $# -gt 0 ] || { echo "ipm-eligible: usage: ipm-eligible.sh <task-file>..." >&2; return 2; }
  local f base id v reason missing=0
  for f in "$@"; do
    if [ ! -f "$f" ]; then
      printf 'missing\t%s\n' "$f"
      missing=1
      continue
    fi
    base="$(basename "$f")"
    id="$(printf '%s' "$base" | grep -oE '^T[0-9]{8}-[0-9]{6}' || true)"
    IFS=$'\t' read -r v reason <<<"$(_ipm_eligible_verdict "$f")"
    printf '%s\t%s\t%s\n' "$v" "$id" "$reason"
  done
  [ "$missing" -eq 0 ] || return 3
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ipm-eligible "$@"
fi
