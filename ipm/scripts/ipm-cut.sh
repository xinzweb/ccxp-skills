#!/usr/bin/env bash
# ipm/scripts/ipm-cut.sh — /ipm step 5 "Cut candidates" as one deterministic write.
#
# For every task cut at this IPM (which tasks are cut stays judgment, /ipm step 4):
#   1. NEXT_MON = <scheduled> + 7 days.
#   2. Set the task's `scheduled:` frontmatter to NEXT_MON, forward-only: an empty or
#      earlier value is replaced, a missing field is added, a later value is kept.
#      The field is never cleared.
#   3. Create dev/JOURNAL/<NEXT_MON>-ipm-weekly.md (the pre-IPM staging stub) when missing.
#   4. Pre-append a `### Re-surfaced <today> (cut at IPM)` sub-section for the task under
#      the stub's `## Candidates`. A task already pre-appended is not added twice.
#
# Output, one line per fact, tab separated:
#   next-monday<TAB><date>
#   stub<TAB><path><TAB>created|existing
#   advance<TAB><id><TAB><old><TAB><new><TAB>set|kept
#   resurface<TAB><id><TAB>added|already
#   missing<TAB><id>                       (no dev/TODO file; exit 3 at the end)
#
# Usage: ipm-cut.sh --scheduled YYYY-MM-DD [--today YYYY-MM-DD] [--todo-dir dev/TODO]
#                   [--journal-dir dev/JOURNAL] [--cut T<id> "<reason>"]...
#   --scheduled   this IPM's Monday (step 0's ${SCHEDULED})
#   --today       date shown in the Re-surfaced heading (default $IPM_TODAY, else today)
set -euo pipefail

function _ipm_cut_add_days() {
  local d="$1" n="$2"
  date -d "$d +$n days" +%F 2>/dev/null || date -j -v+"$n"d -f %Y-%m-%d "$d" +%F
}

function _ipm_cut_fm() {
  local file="$1" field="$2"
  awk -v f="$field" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && $0 ~ "^"f":" { sub("^"f":[ ]?", ""); print; exit }
  ' "$file" | sed -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/"
}

function _ipm_cut_title() {
  sed -n 's/^# //p' "$1" | head -1 | sed -E 's/^T[0-9]{8}-[0-9]{6}:[[:space:]]*//'
}

# Set `scheduled:` in the frontmatter of $1 to $2 (replace, or add before the closing fence).
function _ipm_cut_set_scheduled() {
  local file="$1" date="$2" tmp
  tmp="$(mktemp)"
  awk -v d="$date" '
    NR==1 && $0=="---" { infm=1; print; next }
    infm && /^scheduled:/ { print "scheduled: " d; done=1; next }
    infm && $0=="---" { if (!done) print "scheduled: " d; infm=0; print; next }
    { print }
  ' "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# Append the file $2 at the end of the `## Candidates` section of stub $1.
function _ipm_cut_append_candidates() {
  local stub="$1" block="$2" tmp
  grep -q '^## Candidates' "$stub" || printf '\n## Candidates\n' >> "$stub"
  tmp="$(mktemp)"
  awk -v blockfile="$block" '
    function flush(gap,   line) {
      pend = 0
      while ((getline line < blockfile) > 0) print line
      close(blockfile); flushed = 1
      if (gap) print ""
    }
    /^## / {
      if (in_cand && !flushed) flush(1)
      in_cand = ($0 ~ /^## Candidates/)
    }
    in_cand && /^$/ { pend++; next }
    { for (; pend > 0; pend--) print ""; print }
    END { if (in_cand && !flushed) flush(0) }
  ' "$stub" > "$tmp"
  cat "$tmp" > "$stub"
  rm -f "$tmp"
}

function ipm-cut() {
  local todo="dev/TODO" journal="dev/JOURNAL" scheduled="" today="${IPM_TODAY:-$(date +%F)}"
  local -a ids=() reasons=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --scheduled) [ $# -ge 2 ] || { echo "ipm-cut: --scheduled needs a value" >&2; return 2; }; scheduled="$2"; shift 2 ;;
      --today) [ $# -ge 2 ] || { echo "ipm-cut: --today needs a value" >&2; return 2; }; today="$2"; shift 2 ;;
      --todo-dir) [ $# -ge 2 ] || { echo "ipm-cut: --todo-dir needs a value" >&2; return 2; }; todo="$2"; shift 2 ;;
      --journal-dir) [ $# -ge 2 ] || { echo "ipm-cut: --journal-dir needs a value" >&2; return 2; }; journal="$2"; shift 2 ;;
      --cut)
        [ $# -ge 3 ] || { echo "ipm-cut: --cut needs <id> and <reason>" >&2; return 2; }
        [[ "$2" =~ ^T[0-9]{8}-[0-9]{6}$ ]] || { echo "ipm-cut: bad task id: $2" >&2; return 2; }
        ids+=("$2"); reasons+=("$3"); shift 3 ;;
      -h|--help) sed -n '2,23p' "${BASH_SOURCE[0]}"; return 0 ;;
      *) echo "ipm-cut: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  [[ "$scheduled" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "ipm-cut: --scheduled YYYY-MM-DD is required" >&2; return 2; }
  [[ "$today" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "ipm-cut: bad --today: $today" >&2; return 2; }

  local next friday stub state
  next="$(_ipm_cut_add_days "$scheduled" 7 2>/dev/null)" || { echo "ipm-cut: not a real date: $scheduled" >&2; return 2; }
  printf 'next-monday\t%s\n' "$next"
  [ "${#ids[@]}" -gt 0 ] || return 0

  stub="$journal/${next}-ipm-weekly.md"
  if [ -e "$stub" ]; then
    state=existing
  else
    friday="$(_ipm_cut_add_days "$next" 4)"
    mkdir -p "$journal"
    printf '# Weekly Focus: %s (Mon) → %s (Fri)\n\n**Status**: Pre-IPM staging — candidates accumulate here.\n\n## Candidates\n' \
      "$next" "$friday" > "$stub"
    state=created
  fi
  printf 'stub\t%s\t%s\n' "$stub" "$state"

  local i id tf old block missing=0
  block="$(mktemp)"
  for i in "${!ids[@]}"; do
    id="${ids[$i]}"
    tf="$(ls "$todo/$id"-*.md 2>/dev/null | head -1 || true)"
    if [ -z "$tf" ]; then
      printf 'missing\t%s\n' "$id"
      missing=1
      continue
    fi
    old="$(_ipm_cut_fm "$tf" scheduled)"
    if [ -z "$old" ] || [[ "$old" < "$next" ]]; then
      _ipm_cut_set_scheduled "$tf" "$next"
      printf 'advance\t%s\t%s\t%s\tset\n' "$id" "$old" "$next"
    else
      printf 'advance\t%s\t%s\t%s\tkept\n' "$id" "$old" "$old"
    fi

    if grep -q "^- Task: $id " "$stub"; then
      printf 'resurface\t%s\talready\n' "$id"
      continue
    fi
    printf '\n### Re-surfaced %s (cut at IPM)\n\n- Task: %s — %s\n- Why this iteration: cut at the %s IPM — %s\n' \
      "$today" "$id" "$(_ipm_cut_title "$tf")" "$scheduled" "${reasons[$i]:-no reason given}" > "$block"
    _ipm_cut_append_candidates "$stub" "$block"
    printf 'resurface\t%s\tadded\n' "$id"
  done
  rm -f "$block"
  [ "$missing" -eq 0 ] || return 3
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ipm-cut "$@"
fi
