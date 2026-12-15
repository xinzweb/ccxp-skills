#!/usr/bin/env bash
# retro/scripts/stale-escalations.sh — /retro Phase 1c: sweep stale-by-event escalations.
#
# Walks `threads.sh list --unresolved` and, per entry:
#   Rule A  key ends `-pr<N>` (pattern `T<digits>-<digits>-pr<N>`) and `gh pr view <N>` says MERGED:
#           resolve at the PR's mergedAt.
#   Rule B  else, a `dev/JOURNAL/*T<id>-*.md` exists (`<id>` = the key minus a `-pr<N>` suffix):
#           resolve now. Rule A wins when both match (the merge time is the truer "resolved when").
#   else    sent more than 14 days ago: surfaced for the retro report, never auto-resolved.
# A gh failure for one PR is a warning on stderr; that entry then falls through to Rule B / surfacing.
#
# stdout (TSV, one line per event, then the counts):
#   resolved-a<TAB><key><TAB><N><TAB><mergedAt>
#   resolved-b<TAB><key><TAB><journal file name>
#   surfaced<TAB><key><TAB><age days><TAB><type><TAB><sent_at><TAB><summary>
#   counts<TAB>auto_resolved_a=<n><TAB>auto_resolved_b=<n><TAB>stale_surfaced=<n>
# Exit: 0 ok (counts line always printed), 2 usage, 4 threads file malformed (nothing changed).
#
# Usage: stale-escalations.sh [--threads-file F] [--journal-dir dev/JOURNAL]
# Env: STALE_ESCALATIONS_GH  gh command (default `bash <skills-root>/_gh/gh.sh`; tests fake it)
#      NOW=<YYYY-MM-DDTHH:MM:SSZ> pins the clock (see _date/date.sh); THREADS_FILE as for threads.sh
set -euo pipefail

_SE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../../_date/date.sh
source "$_SE_ROOT/_date/date.sh"

function stale-escalations() {
  local threads_file="" journal="dev/JOURNAL"
  while [ $# -gt 0 ]; do
    case "$1" in
      --threads-file|--journal-dir)
        [ $# -ge 2 ] || { echo "stale-escalations: $1 needs a value" >&2; return 2; }
        if [ "$1" = "--threads-file" ]; then threads_file="$2"; else journal="$2"; fi
        shift 2 ;;
      -h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//; /^set -/d'; return 0 ;;
      *) echo "stale-escalations: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  local -a th=(bash "$_SE_ROOT/_threads/threads.sh")
  [ -z "$threads_file" ] || th+=(--file "$threads_file")
  local -a gh_cmd
  if [ -n "${STALE_ESCALATIONS_GH:-}" ]; then read -r -a gh_cmd <<<"$STALE_ESCALATIONS_GH"; else gh_cmd=(bash "$_SE_ROOT/_gh/gh.sh"); fi

  local rows rc=0
  rows="$("${th[@]}" list --unresolved)" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"

  local cutoff n_a=0 n_b=0 n_s=0
  cutoff="$(d_ago 14)"
  local key _resolved type sent summary
  # Tab is IFS whitespace and would collapse an empty type/sent_at field: split on the unit separator.
  while IFS=$'\x1f' read -r key _resolved type sent summary; do
    [ -n "$key" ] || continue
    local pr="" view state merged_at id jfile
    if [[ "$key" =~ ^T[0-9]+-[0-9]+-pr([0-9]+)$ ]]; then
      pr="${BASH_REMATCH[1]}"
      if view="$("${gh_cmd[@]}" pr view "$pr" --json state,mergedAt 2>/dev/null </dev/null)" \
        && state="$(jq -r '.state // ""' <<<"$view" 2>/dev/null)" \
        && merged_at="$(jq -r '.mergedAt // ""' <<<"$view" 2>/dev/null)"; then
        if [ "$state" = "MERGED" ]; then
          if "${th[@]}" resolve "$key" --at "$merged_at" \
            --resolution "PR #$pr merged $merged_at — auto-resolved by retro Phase 1c (stale-by-event)" </dev/null; then
            n_a=$((n_a + 1))
            printf 'resolved-a\t%s\t%s\t%s\n' "$key" "$pr" "$merged_at"
          else
            echo "stale-escalations: could not resolve $key (exit $?)" >&2
          fi
          continue
        fi
      else
        echo "stale-escalations: gh pr view $pr failed; Rule A skipped for $key" >&2
      fi
    fi
    id="${key%%-pr[0-9]*}"
    if [[ "$key" == T* ]]; then
      jfile="$(compgen -G "$journal/*${id}-*.md" | sort | head -n 1 || true)"
      if [ -n "$jfile" ]; then
        if "${th[@]}" resolve "$key" \
          --resolution "Task closed in dev/JOURNAL/$(basename "$jfile") — auto-resolved by retro Phase 1c (stale-by-event)" </dev/null; then
          n_b=$((n_b + 1))
          printf 'resolved-b\t%s\t%s\n' "$key" "$(basename "$jfile")"
        else
          echo "stale-escalations: could not resolve $key (exit $?)" >&2
        fi
        continue
      fi
    fi
    # Neither rule: surface when older than 14 days (an entry without sent_at has no age: left out).
    if [ -n "$sent" ] && [[ "$sent" < "$cutoff" ]]; then
      n_s=$((n_s + 1))
      local sent_epoch age="?"
      if sent_epoch="$(d_epoch "${sent%%T*}" 2>/dev/null)"; then age=$(( ($(d_now_epoch) - sent_epoch) / 86400 )); fi
      printf 'surfaced\t%s\t%s\t%s\t%s\t%s\n' "$key" "$age" "$type" "$sent" "$summary"
    fi
  done < <(printf '%s\n' "$rows" | tr '\t' '\037')
  printf 'counts\tauto_resolved_a=%s\tauto_resolved_b=%s\tstale_surfaced=%s\n' "$n_a" "$n_b" "$n_s"
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  stale-escalations "$@"
fi
