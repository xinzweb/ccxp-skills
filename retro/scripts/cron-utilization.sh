#!/usr/bin/env bash
# retro/scripts/cron-utilization.sh — /retro Phase 1 step 11: per-day cron utilization from the ccxp logs.
#
# One line per day, read from `ccxp-<YYYYMMDD>.log` (or `.log.gz`; the `.log` wins when both exist):
#   <YYYYMMDD> active=<N>min cost=$<X> tools=<N> stop=<reason|-> preflight=<actionable>/<actionable+idle>
#   active     sum of the `DONE duration=<s>s` wall-times, in minutes (actual model work), rounded
#   cost       the largest `cost=$<X>` (DONE lines repeat the cumulative session cost on `--continue` resumes)
#   tools      count of `] TOOL ` lines
#   stop       the last `STOPPED reason=<r>` ("-" when none)
#   preflight  `PREFLIGHT actionable` count over actionable + `PREFLIGHT idle` (0/0 on a pre-gate log)
# Names that are not `ccxp-<8 digits>.log[.gz]` are skipped; an unreadable or corrupt file skips its day with a
# note on stderr. No day in range prints nothing.
# Exit: 0 ok, 2 usage, 3 log dir missing or unreadable.
#
# Usage: cron-utilization.sh <log-dir> [--since <YYYY-MM-DD|ISO timestamp>]
#   --since keeps days on or after that date (first 10 characters used, so `$SINCE_ISO` works as is).
set -euo pipefail

# _cu_read <file>: the log text, gunzipped when needed.
function _cu_read() {
  case "$1" in
    *.gz) gzip -dc "$1" ;;
    *) cat "$1" ;;
  esac
}

# _cu_day_line <day> <file>: the output line for one day's log.
function _cu_day_line() {
  local day="$1" text act cost tools stop fires skips
  text="$(_cu_read "$2")" || { echo "cron-utilization: skipped $day, cannot read ${2##*/}" >&2; return 0; }
  act="$(printf '%s\n' "$text" | { grep -oE 'duration=[0-9.]+s' || true; } | sed 's/^duration=//; s/s$//' \
    | awk '{s+=$1} END{printf "%.0f", s/60}')"
  cost="$(printf '%s\n' "$text" | { grep -oE 'cost=\$[0-9.]+' || true; } | sed 's/^cost=\$//' | sort -n | tail -n 1)"
  tools="$(printf '%s\n' "$text" | grep -c '] TOOL ' || true)"
  stop="$(printf '%s\n' "$text" | { grep -oE 'STOPPED reason=[a-z_]+' || true; } | tail -n 1 | sed 's/.*=//')"
  skips="$(printf '%s\n' "$text" | grep -c 'PREFLIGHT idle' || true)"
  fires="$(printf '%s\n' "$text" | grep -c 'PREFLIGHT actionable' || true)"
  printf '%s active=%smin cost=$%s tools=%s stop=%s preflight=%s/%s\n' \
    "$day" "${act:-0}" "${cost:-0}" "$tools" "${stop:--}" "$fires" "$((fires + skips))"
}

function cron-utilization() {
  local dir="" since=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --since)
        [ $# -ge 2 ] || { echo "cron-utilization: --since needs a value" >&2; return 2; }
        [[ "$2" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}($|[^0-9]) ]] \
          || { echo "cron-utilization: --since wants YYYY-MM-DD or an ISO timestamp, got: $2" >&2; return 2; }
        since="${2:0:4}${2:5:2}${2:8:2}"
        shift 2 ;;
      -h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//; /^set -/d'; return 0 ;;
      -*) echo "cron-utilization: unknown argument: $1" >&2; return 2 ;;
      *)
        [ -z "$dir" ] || { echo "cron-utilization: only one log dir allowed" >&2; return 2; }
        dir="$1"; shift ;;
    esac
  done
  [ -n "$dir" ] || { echo "usage: cron-utilization.sh <log-dir> [--since <date>]" >&2; return 2; }
  [ -d "$dir" ] && [ -r "$dir" ] || { echo "cron-utilization: log dir not readable: $dir" >&2; return 3; }

  local f base day
  local -a files=()
  # `.log` before `.log.gz` for a day, so the first file seen for a day wins.
  while IFS= read -r f; do files+=("$f"); done < <(
    for f in "$dir"/ccxp-*.log "$dir"/ccxp-*.log.gz; do
      [ -f "$f" ] || continue
      base="${f##*/}"
      [[ "$base" =~ ^ccxp-([0-9]{8})\.log(\.gz)?$ ]] || continue
      printf '%s\t%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]:+1}" "$f"
    done | sort -t$'\t' -k1,1 -k2,2 | cut -f1,3
  )
  local seen=""
  for f in "${files[@]+"${files[@]}"}"; do
    day="${f%%$'\t'*}"; f="${f#*$'\t'}"
    [ "$day" != "$seen" ] || continue
    seen="$day"
    [ -z "$since" ] || [ "$day" -ge "$since" ] || continue
    _cu_day_line "$day" "$f"
  done
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  cron-utilization "$@"
fi
