#!/usr/bin/env bash
# Local-lane data for the ccxp-hud band and details (T20261223-305198).
#
#   hud-local-json <show:0|1>
#
# Prints ONE line: `null` (off, or there is nothing to say) or
#   {"up","model","memory","others","pressure","running":[{"job","title","minutes"}],"queued":[..],
#    "done_today","failed_today","claude_today","causes_today","tokens_today","failed_recent"}
# up/model/memory/others/pressure: agent-pairing/scripts/local-job.py hud-probe (loopback GET /api/version and /api/ps only:
# neither loads a model nor renews its keep-alive), answered from a CACHE that a DETACHED refresh rewrites, so a render never
# waits for Ollama. The rest: local-job.py hud-jobs, from the launcher's records (numbers and titles only); not started at all
# until the lane has been used once. Ollama down and no job ever: null.
#
# Lane state: $CCXP_LOCAL_DIR, else <profile>/state/ccxp-local. Cache: $HUD_LOCAL_STATE_DIR, else <profile>/state/hud-local.
# HUD_LOCAL_PROBE_OFF=1: Ollama is not asked (the jobs are still read).
# Test hooks: HUD_LOCAL_SYNC=1 (refresh in the foreground), HUD_LOCAL_TTL (seconds, default 10), HUD_LOCAL_MAX_AGE
# (default 120: an older answer is not shown). The only writes are the cache and its stamp. Silent on any failure.

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"
_HL_JOB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/agent-pairing/scripts/local-job.py"

_hl-mtime() {
  local t
  t=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || t=0
  [[ "$t" =~ ^[0-9]+$ ]] || t=0
  printf '%s' "$t"
}

# $1 cache file -> ask Ollama again and replace the cache. Never fails.
_hl-probe() {
  local out tmp="$1.tmp"   # one name, so a probe that keeps failing leaves nothing behind
  out=$(python3 "$_HL_JOB" hud-probe 2>/dev/null) && [ -n "$out" ] || return 0
  printf '%s\n' "$out" >"$tmp" 2>/dev/null && mv -f "$tmp" "$1" 2>/dev/null
  return 0
}

hud-local-json() {
  local show="${1:-1}" lane="${CCXP_LOCAL_DIR:-}" dir="${HUD_LOCAL_STATE_DIR:-}" probe="null" jobs="null" now last=0 cache
  [ "$show" = 1 ] || { echo null; return 0; }
  [ -n "$lane" ] || { [ -n "${CCXP_PROFILE_DIR:-}" ] && lane="$CCXP_PROFILE_DIR/state/ccxp-local"; }
  [ -n "$dir" ] || { [ -n "${CCXP_PROFILE_DIR:-}" ] && dir="$CCXP_PROFILE_DIR/state/hud-local"; }
  if [ -z "$lane" ] || [ -z "$dir" ] || ! command -v python3 >/dev/null 2>&1; then echo null; return 0; fi
  mkdir -p "$dir" 2>/dev/null || { echo null; return 0; }
  cache="$dir/ollama.json"
  now=$(date +%s)
  [ ! -f "$cache.stamp" ] || last=$(_hl-mtime "$cache.stamp")
  [ "$last" -le "$now" ] || last=0
  if [ "${HUD_LOCAL_PROBE_OFF:-}" != 1 ] && [ $((now - last)) -ge "${HUD_LOCAL_TTL:-10}" ] && : >"$cache.stamp" 2>/dev/null; then
    if [ "${HUD_LOCAL_SYNC:-}" = 1 ]; then
      _hl-probe "$cache"
    else
      ( _hl-probe "$cache" ) </dev/null >/dev/null 2>&1 &
      disown 2>/dev/null || true
    fi
  fi
  if [ -s "$cache" ] && [ $((now - $(_hl-mtime "$cache"))) -le "${HUD_LOCAL_MAX_AGE:-120}" ]; then
    probe=$(jq -c 'if type == "object" then . else null end' "$cache" 2>/dev/null) || probe="null"
  fi
  if [ -d "$lane/jobs" ] || [ -f "$lane/route.jsonl" ]; then jobs=$(CCXP_LOCAL_DIR="$lane" python3 "$_HL_JOB" hud-jobs 2>/dev/null) || jobs="null"; fi
  jq -nc --argjson p "${probe:-null}" --argjson j "${jobs:-null}" '
    if $j == null and ($p.up // false) != true then null
    else {up: (if $p == null then null else $p.up end), model: $p.model, memory: $p.memory, others: ($p.others // 0),
          pressure: $p.pressure}
         + ($j // {running: [], queued: [], done_today: 0, failed_today: 0, claude_today: 0, causes_today: {}, tokens_today: 0, failed_recent: false})
    end' 2>/dev/null || echo null
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  hud-local-json "$@"
fi
