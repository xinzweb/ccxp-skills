#!/usr/bin/env bash
# Ops KPI cell data for the ccxp-hud band (hud-data.sh sources this).
#
# hud-kpi-json <repo-name>  prints {"ci_green":6,"backlog":4,"ttfr_h":28.8,"ttr_h":120,"at":<epoch>} or "null".
#
# Source: the KPI file a routine writes, ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-kpi/<repo>.json (read-only here).
# Fields read (all optional, a missing or non-numeric one is simply left out of the answer):
#   ci.green_of_7, support.backlog, support.ttfr.p90_hours, support.ttr.median_hours, generated_at (ISO 8601 UTC, or epoch seconds).
# The answer is "null" (the cell is absent, never an error) when the file is missing, unreadable, not JSON, has no usable
# value, has no readable generated_at, or generated_at is older than HUD_KPI_MAX_AGE (default 172800 s = 2 days) or in the future.
# Local file read only: no network, no writes, no background work; bounded by jq on one small file.
#
# Overrides (also test hooks): HUD_KPI_DIR, HUD_KPI_OFF=1 (no lookup), HUD_KPI_MAX_AGE, HUD_KPI_NOW (fake epoch).

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"

hud-kpi-json() {
  local repo="${1:-}" dir file now max out=""
  [ "${HUD_KPI_OFF:-}" != 1 ] || { printf 'null'; return 0; }
  # the repo name becomes a file name: plain characters only, never a path
  [[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { printf 'null'; return 0; }
  dir="${HUD_KPI_DIR:-${CCXP_PROFILE_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}/ccxp-kpi}" # profile-dir-ok
  file="$dir/$repo.json"
  [ -f "$file" ] && [ -r "$file" ] || { printf 'null'; return 0; }
  now="${HUD_KPI_NOW:-$(date +%s)}"
  max="${HUD_KPI_MAX_AGE:-172800}"
  [[ "$max" =~ ^[0-9]+$ ]] || max=172800
  out=$(head -c 1048576 "$file" 2>/dev/null | jq -c --argjson now "$now" --argjson max "$max" '
    def n: if type == "number" and . >= 0 then . else empty end;
    def g(f): [try (f | n) catch empty] | first;
    def at: if type == "number" then . else (sub("\\.[0-9]+"; "") | fromdateiso8601) end;
    def put($k; $v): if $v == null then {} else {($k): $v} end;
    select(type == "object")
    | ([try (.generated_at | at) catch empty] | first) as $t
    | select($t != null and $t <= $now and ($now - $t) <= $max)
    | ({at: $t}
       + put("ci_green"; g(.ci.green_of_7))
       + put("backlog"; g(.support.backlog))
       + put("ttfr_h"; g(.support.ttfr.p90_hours))
       + put("ttr_h"; g(.support.ttr.median_hours)))
    | select(length > 1)' 2>/dev/null | head -n1) || out=""
  printf '%s' "${out:-null}"
}
