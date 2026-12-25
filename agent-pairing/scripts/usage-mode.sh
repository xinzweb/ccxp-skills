#!/usr/bin/env bash
# usage-mode.sh: token throttling mode GREEN|AMBER|RED from the HUD rate cache (T20261217-333788). The ONE implementation
# of the formula: the HUD (helper snapshot), the RED hook and the persona all read this script, none re-implement it.
# Read-only toward the repo, the ledger and the rate cache; its only write is its own small state file (hysteresis).
#
#   usage-mode.sh [--explain | --json | --display] [--no-write]    (--display: `🟡 AMBER`, for people; the default stays the bare word)
#
# Mode effect (d258, amended by d100000201/d100000202, T20261220-399715): DOP only, never a model switch. GREEN no new cap, AMBER 1 job at
# a time, RED 0 (no new job at all, no override); an owner cap (dop-gate.sh cap) lowers GREEN only. `um-dop-of MODE` is the ONE
# mode to DOP table (dop-gate.sh sources it). --explain prints the DOP on its second line, then one line per window.
#
# Inputs: `hud-rate-cache.sh read` (used %, reset time) and `history` / `history-week` (usage samples). HUD_RATE_NOW is the
# test clock. A window that is absent, rolled (reset time unknown or passed) or empty is GREEN; no data at all prints GREEN
# (fail open; so is a cache that stops being written: `used` freezes and the rate decays toward GREEN). Exit 0 always, except a bad option (64).
#
# Formula, per window (W = window length: DAY 5 h, WEEK 168 h; c = W / 10 = one cell of time):
#   elapsed e = now - (resets_at - W);  used u in 0..1;  fill f = 10 * u (cells)
#   rate r = (u - u0) / (now - t0), where (t0, u0) is the LATEST sample at least USAGE_MODE_SPAN = c old (the window start,
#            u0 = 0, is a sample too); with no such sample (e < c) r = u / c.   A trailing span is never shorter than c, so a
#            burst of 5% in the first 2 minutes counts as 5% per 30 minutes (DAY) and the marker stays on cell 10.
#   projected runout from window start T = e + (1 - u) / r  (r <= 0 or no usage: the window end or later)
#   marker p = min(10, 10 * T / W) in cells (cell k = k tenths of W); drawn at round(p), at least 1; u >= 1: p = 10 * e / W
#   colour (d100000190, amended by T20261220-896827 and d100000224): RED when f >= p, the fill has reached the projected run-out itself, no
#           margin before it (hysteresis USAGE_MODE_HYST = 0.2 cell: a window that was RED stays RED until f < p - 0.2, but only while a
#           run-out before the reset is projected: used never falls before the reset, so at p = 10 it would keep a slow window RED from
#           98% to the reset). A slow window is thus RED at 100% only. Else AMBER whenever the window's projected run-out comes before its reset (runout_h not
#           null, i.e. p < 10 with NO rounding: a run-out at 119.9 h of 126 h left is AMBER even though the HUD draws the marker on cell
#           10); GREEN only when no window runs out before its reset (p = 10; a tolerance of 1e-6 cell keeps a run-out exactly at the
#           reset GREEN). Nothing used: GREEN.
#           Early-window guard: the burn rate is noisy early on, so (a) no AMBER while the window is younger than USAGE_MODE_WARMUP
#           = 900 s (RED still applies), and (b) a window that was AMBER or RED goes back to GREEN only after it has stayed free of a
#           run-out before the reset for USAGE_MODE_HOLD = 600 s (with the exact threshold this also stops flapping while the run-out
#           hovers at the reset). State kept per window in <cache dir>/usage-mode.json (colour, reset time, and `clear`: since when
#           no run-out is projected; ignored once the window's reset time differs). Both are env-overridable.
#   mode = the worst window colour (RED > AMBER > GREEN).
set -euo pipefail

_UM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_UM_RATE="$_UM_DIR/../../hud/scripts/hud-rate-cache.sh"

USAGE_MODE_SPAN_DAY=1800       # trailing-rate span of the DAY window: one cell of time, seconds (5 h / 10)
USAGE_MODE_SPAN_WEEK=60480     # ... of the WEEK window: 16.8 h
USAGE_MODE_HYST="${USAGE_MODE_HYST:-0.2}"        # cells of extra margin before leaving RED (only while p < 10)
USAGE_MODE_WARMUP="${USAGE_MODE_WARMUP:-900}"    # seconds: no AMBER (only RED) while the window is younger than this
USAGE_MODE_HOLD="${USAGE_MODE_HOLD:-600}"        # seconds with no run-out before the reset before AMBER/RED returns to GREEN

# um-dop-of MODE -> the mode's own DOP: unlimited | 1 | 0 (the owner cap is applied by dop-gate.sh, not here).
function um-dop-of() { case "$1" in RED) echo 0 ;; AMBER) echo 1 ;; *) echo unlimited ;; esac; }

function um-now() { printf '%s' "${HUD_RATE_NOW:-$(date +%s)}"; }

# um-input KEY HISTORY_SUBCOMMAND WINDOW_SEC SPAN_SEC LABEL RATE_JSON NOW -> one JSON line: the inputs of one window.
function um-input() {
  local key="$1" sub="$2" wsec="$3" span="$4" label="$5" rate="$6" now="$7" resets hist=""
  resets=$(jq -r --arg k "$key" '.[$k].resets_at // empty' <<<"$rate" 2>/dev/null) || resets=""
  if [ -n "$resets" ]; then hist=$(bash "$_UM_RATE" "$sub" "$resets" 2>/dev/null) || hist=""; fi
  [ -n "$hist" ] || hist='[]'
  jq -c --arg k "$key" --arg label "$label" --argjson w "$wsec" --argjson span "$span" --argjson hist "$hist" --argjson now "$now" \
    '{label: $label, key: $k, W: $w, span: $span, samples: $hist, used: (.[$k].used_percentage // null), resets: (.[$k].resets_at // null)}
     | if .resets != null and .resets <= $now then .used = null | .resets = null else . end' <<<"$rate"
}

# Stdin: {now, hyst, prev, windows:[...inputs]}. Stdout: {mode, windows:[{label,used,rate_pct_h,runout_h,cell,p,fill,colour,known,resets}]}.
function um-compute() {
  jq -c '
    def rank: if . == "RED" then 2 elif . == "AMBER" then 1 else 0 end;
    def one($now; $hyst; $prev; $warm; $hold):
      . as $w
      | if .used == null or .resets == null then
          {label, known: false, used: 0, rate_pct_h: 0, runout_h: null, p: 10, cell: 10, fill: 0, colour: "GREEN", resets: null}
        else
          (.W / 10) as $c
          | (.resets - .W) as $start
          | ($now - $start) as $e
          | (.used / 100) as $u
          | ([{t: $start, u: 0}] + [.samples[] | {t: (if .t < $start then $start else .t end), u: .u}]) as $pts
          | ([$pts[] | select(.t <= $now - $w.span)] | last) as $ref
          | (if $ref != null and ($now - $ref.t) > 0 then (($u - $ref.u / 100) / ($now - $ref.t)) else ($u / (if $w.span > $c then $w.span else $c end)) end) as $r0
          | (if $r0 < 0 then 0 else $r0 end) as $rate
          | (if $u >= 1 then $e
             elif $rate <= 1e-12 then (.W * 10)
             else ($e + (1 - $u) / $rate) end) as $T
          | ([10, (10 * $T / .W)] | min) as $p
          | ($u * 10) as $f
          | (($prev[.label] // null) | if type == "object" and (((.resets // 0) - $w.resets) | fabs) < 60 then . else null end) as $pv
          | (if $pv != null then $pv.colour else "GREEN" end) as $was
          | ($p >= 10 - 1e-6) as $norun
          | (if $was == "RED" and ($norun | not) then $hyst else 0 end) as $hr
          | (if $norun then (($pv.clear // null) // $now) else null end) as $clear
          | (($was == "RED" or $was == "AMBER") and $norun and ($now - $clear) < $hold) as $holding
          | (if $u <= 0 then "GREEN"
             elif $f >= $p - $hr - 1e-6 then "RED"
             elif $holding then "AMBER"
             elif $norun then "GREEN"
             elif $e < $warm and $was != "AMBER" and $was != "RED" then "GREEN"
             else "AMBER" end) as $colour
          | {label, known: true, used: .used, rate_pct_h: (($rate * 3600 * 100) * 10 | round / 10),
             runout_h: (if $u < 1 and $norun then null else (($T - $e) / 3600 * 10 | round / 10) end),
             p: ($p * 100 | round / 100), cell: ([1, ($p | round)] | max), fill: ($f * 100 | round / 100),
             colour: $colour, clear: (if $u <= 0 then null else $clear end), resets: .resets}
        end;
    .now as $now | .hyst as $hyst | .prev as $prev | .warm as $warm | .hold as $hold
    | [.windows[] | one($now; $hyst; $prev; $warm; $hold)] as $ws
    | {mode: ([$ws[].colour] | max_by(rank) // "GREEN"), windows: $ws}'
}

function um-state-file() {
  local d
  d=$(bash "$_UM_RATE" path 2>/dev/null) || return 1
  printf '%s/usage-mode.json' "$(dirname "$d")"
}

function usage-mode() {
  local fmt=mode write=1 rate now state prev='{}' day week out
  while [ $# -gt 0 ]; do
    case "$1" in
      --explain) fmt=explain ;;
      --json) fmt=json ;;
      --display) fmt=display ;;
      --no-write) write=0 ;;
      *) echo "usage: usage-mode.sh [--explain | --json | --display] [--no-write]" >&2; return 64 ;;
    esac
    shift
  done
  now=$(um-now); now=${now%.*}
  command -v jq >/dev/null 2>&1 || { echo GREEN; return 0; }
  rate=$(bash "$_UM_RATE" read 2>/dev/null) || rate='{}'
  [ -n "$rate" ] || rate='{}'
  state=$(um-state-file 2>/dev/null) || state=""
  if [ -n "$state" ] && [ -r "$state" ]; then prev=$(jq -c 'if type == "object" then . else {} end' "$state" 2>/dev/null) || prev='{}'; fi
  day=$(um-input five_hour history 18000 "$USAGE_MODE_SPAN_DAY" DAY "$rate" "$now") || { echo GREEN; return 0; }
  week=$(um-input seven_day history-week 604800 "$USAGE_MODE_SPAN_WEEK" WEEK "$rate" "$now") || { echo GREEN; return 0; }
  out=$(jq -nc --argjson now "$now" --argjson hyst "$USAGE_MODE_HYST" --argjson warm "$USAGE_MODE_WARMUP" --argjson hold "$USAGE_MODE_HOLD" --argjson prev "$prev" --argjson d "$day" --argjson w "$week" \
    '{now: $now, hyst: $hyst, warm: $warm, hold: $hold, prev: $prev, windows: [$d, $w]}' | um-compute) || { echo GREEN; return 0; }
  if [ "$write" = 1 ] && [ -n "$state" ]; then
    (
      umask 077
      mkdir -p "$(dirname "$state")" 2>/dev/null || exit 0
      jq -c '[.windows[] | select(.known) | {key: .label, value: {colour, resets, clear}}] | from_entries' <<<"$out" >"$state.tmp.$$" 2>/dev/null \
        && mv -f "$state.tmp.$$" "$state" 2>/dev/null || command rm -f "$state.tmp.$$" 2>/dev/null
    ) || true
  fi
  case "$fmt" in
    json) printf '%s\n' "$out" ;;
    explain)
      jq -r --arg dop "$(um-dop-of "$(jq -r .mode <<<"$out")")" '.mode, "DOP \($dop)", (.windows[] | if .known then "\(.label): used \(.used)% rate \(.rate_pct_h)%/h \(if .runout_h == null then "no runout before the reset" else "runs out in \(.runout_h)h" end) marker cell \(.cell) (p \(.p)) fill \(.fill) \(.colour)" else "\(.label): no live window, GREEN" end)' <<<"$out" ;;
    display) jq -r '.mode | (if . == "RED" then "🔴 " elif . == "AMBER" then "🟡 " else "🟢 " end) + .' <<<"$out" ;;
    *) jq -r '.mode' <<<"$out" ;;
  esac
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  usage-mode "$@"
fi
