#!/usr/bin/env bash
# usage-mode.sh: token throttling mode GREEN|AMBER|RED from the HUD rate cache (T20261217-333788). The ONE implementation
# of the formula: the HUD (helper snapshot), the RED hook and the persona all read this script, none re-implement it.
# Read-only toward the repo, the ledger and the rate cache; it writes its own small state file (hysteresis) and, through
# hud-plan.sh, the cached plan name.
#
#   usage-mode.sh [--explain | --json | --display] [--no-write]    (--display: `🟡 AMBER`, for people; the default stays the bare word)
#
# Mode effect (d258, amended by d100000201/d100000202, T20261220-399715): DOP only, never a model switch. GREEN no new cap, AMBER 1 job at
# a time, RED 0 (no new job at all, no override); an owner cap (dop-gate.sh cap) lowers GREEN only. `um-dop-of MODE` is the ONE
# mode to DOP table (dop-gate.sh sources it). --explain prints the DOP on its second line, then one line per window.
#
# Inputs: `hud-rate-cache.sh read` (used %, reset time, the times of the reading) and `history` / `history-week` (usage
# samples). HUD_RATE_NOW is the test clock. No data at all prints GREEN (fail open), and so does a window whose reset has
# passed or that was never seen. Exit 0 always, except a bad option (64).
#
# A missing or old reading never loosens the mode by itself (T20261229-272826):
#   - a window is computed as of its reading's `as_of` (the last response that brought or confirmed it), not as of now, so
#     the rate does not decay while nobody asks; its own reset still ends it. A reading without `as_of` counts as now.
#   - a window the cache no longer has keeps the colour of the state file until the reset time saved there has passed.
# A live lower reading loosens at once: after a fall of more than one point the saved colour and its hold are dropped.
#
# A window set back inside one reset time (the provider may do that at any time): the samples before the fall no longer
# count for the rate and the run-out. The fall is where the cache says (`dropped_at`, `dropped_to`) or, without that, the
# last place where a sample is more than one point above the next one (or above the reading). The rate is then what was
# used since the fall, over the span below at the least.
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
#
# A plan without a five-hour limit (T20270101-343739): Claude Code sends no five-hour window there. On such a plan
# (hud-plan.sh), with no live five-hour reading and a live weekly one, --json marks DAY `unlimited` and --explain says so.
# It is words only: the window stays unknown, so the mode comes out as without it (WEEK, and a DAY colour still kept).
set -euo pipefail

_UM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_UM_RATE="$_UM_DIR/../../hud/scripts/hud-rate-cache.sh"
_UM_PLAN="$_UM_DIR/../../hud/scripts/hud-plan.sh"
USAGE_MODE_NO_DAY_LIMIT=Ultra  # the plan name without a five-hour limit

USAGE_MODE_SPAN_DAY=1800       # trailing-rate span of the DAY window: one cell of time, seconds (5 h / 10)
USAGE_MODE_SPAN_WEEK=60480     # ... of the WEEK window: 16.8 h
USAGE_MODE_HYST="${USAGE_MODE_HYST:-0.2}"        # cells of extra margin before leaving RED (only while p < 10)
USAGE_MODE_WARMUP="${USAGE_MODE_WARMUP:-900}"    # seconds: no AMBER (only RED) while the window is younger than this
USAGE_MODE_HOLD="${USAGE_MODE_HOLD:-600}"        # seconds with no run-out before the reset before AMBER/RED returns to GREEN
USAGE_MODE_STUCK="${USAGE_MODE_STUCK:-10800}"    # seconds of responses that left a reading unchanged before it is marked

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
    '(.[$k] // {}) as $x
     | {label: $label, key: $k, W: $w, span: $span, samples: $hist, used: ($x.used_percentage // null), resets: ($x.resets_at // null),
        as_of: ($x.as_of // 0), since: ($x.changed_at // null), busy: ($x.busy_s // 0), dropped_at: ($x.dropped_at // null), dropped_to: ($x.dropped_to // null)}
     | if .resets != null and .resets <= $now then .used = null | .resets = null else . end' <<<"$rate"
}

# Stdin: {now, hyst, warm, hold, stuck, prev, windows:[...inputs]}. Stdout: {mode, windows:[{label,known,used,rate_pct_h,runout_h,cell,p,fill,colour,
# resets, and for a known window clear, dropped, as_of, since, stuck}]}. An unknown window has null for used, rate and resets.
function um-compute() {
  jq -c '
    def rank: if . == "RED" then 2 elif . == "AMBER" then 1 else 0 end;
    def one($now; $hyst; $prev; $warm; $hold; $stuck):
      . as $w
      | (($prev[.label] // null) | if type == "object" then . else null end) as $p0
      | if .used == null or .resets == null then
          (if $p0 != null and ($p0.resets // 0) > $now then $p0.colour else "GREEN" end) as $kept
          | {label, known: false, used: null, rate_pct_h: null, runout_h: null, p: 10, cell: 10, fill: 0, colour: $kept, resets: null}
        else
          (.W / 10) as $c
          | (if .span > $c then .span else $c end) as $floor
          | (.resets - .W) as $start
          | (if .as_of > 0 then ([([.as_of, $start] | max), $now] | min) else $now end) as $t
          | ($t - $start) as $e
          | (.used / 100) as $u
          | (.dropped_at != null and .dropped_to != null and .dropped_at >= $start and .dropped_at <= $t) as $marked
          | (if $marked then {t: .dropped_at, u: (.dropped_to / 100)} else {t: $start, u: 0} end) as $base
          | ([$base] + ([.samples[] | {t: (if .t < $start then $start else .t end), u: (.u / 100)}
                          | select(.t <= $t and (($marked | not) or .t > $base.t))] | sort_by(.t))) as $pts
          | ($pts + [{t: $t, u: $u}]) as $all
          | ([range(0; ($all | length) - 1) | select($all[.].u - $all[. + 1].u > 0.01 + 1e-9)] | last) as $fall
          | (if $fall == null then $pts else $all[$fall + 1:] end) as $since_fall
          | ($marked or $fall != null) as $fell
          | (if $fell then $since_fall[0].t else null end) as $mark
          | ([$since_fall[] | select(.t <= $t - $w.span)] | last) as $ref
          | (if $ref != null and ($t - $ref.t) > 0 then (($u - $ref.u) / ($t - $ref.t))
             elif $fell then (($u - $since_fall[0].u) / $floor)
             else ($u / $floor) end) as $r0
          | (if $r0 < 0 then 0 else $r0 end) as $rate
          | (if $u >= 1 then $e
             elif $rate <= 1e-12 then (.W * 10)
             else ($e + (1 - $u) / $rate) end) as $T
          | ([10, (10 * $T / .W)] | min) as $p
          | ($u * 10) as $f
          | (if $p0 != null and ((($p0.resets // 0) - $w.resets) | fabs) < 60
                  and ($mark == null or $p0.dropped == $mark)
                  and ($p0.used == null or $p0.used - $w.used <= 1) then $p0 else null end) as $pv
          | (if $pv != null then $pv.colour else "GREEN" end) as $was
          | ($p >= 10 - 1e-6) as $norun
          | (if $was == "RED" and ($norun | not) then $hyst else 0 end) as $hr
          | (if $norun then (($pv.clear // null) // $now) else null end) as $clear
          | (($was == "RED" or $was == "AMBER") and $norun and ($now - $clear) < $hold) as $holding
          | (if $u <= 0 then "GREEN"
             elif $f >= $p - $hr - 1e-6 then "RED"
             elif $holding then "AMBER"
             elif $norun then "GREEN"
             elif ($now - $start) < $warm and $was != "AMBER" and $was != "RED" then "GREEN"
             else "AMBER" end) as $colour
          | {label, known: true, used: .used, rate_pct_h: (($rate * 3600 * 100) * 10 | round / 10),
             runout_h: (if $u < 1 and $norun then null else (([$T - $e - ($now - $t), 0] | max) / 3600 * 10 | round / 10) end),
             p: ($p * 100 | round / 100), cell: ([1, ($p | round)] | max), fill: ($f * 100 | round / 100),
             colour: $colour, clear: (if $u <= 0 then null else $clear end), resets: .resets, dropped: $mark,
             as_of: .as_of, since: .since, stuck: (.busy >= $stuck)}
        end;
    .now as $now | .hyst as $hyst | .prev as $prev | .warm as $warm | .hold as $hold | .stuck as $stuck
    | [.windows[] | one($now; $hyst; $prev; $warm; $hold; $stuck)] as $ws
    | {mode: ([$ws[].colour] | max_by(rank) // "GREEN"), windows: $ws}'
}

# um-mark-no-limit RESULT DAY_INPUT WEEK_INPUT -> the result, DAY marked `unlimited` when the plan has no five-hour limit.
# The account file is read only when there is no five-hour reading and there is a weekly one.
function um-mark-no-limit() {
  local out="$1"
  if jq -e -n --argjson d "$2" --argjson w "$3" '$d.used == null and $w.used != null' >/dev/null 2>&1 \
    && [ "$(bash "$_UM_PLAN" 2>/dev/null)" = "$USAGE_MODE_NO_DAY_LIMIT" ]; then
    jq -c '.windows[0].unlimited = true' <<<"$out" 2>/dev/null || printf '%s\n' "$out"
  else
    printf '%s\n' "$out"
  fi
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
  out=$(jq -nc --argjson now "$now" --argjson hyst "$USAGE_MODE_HYST" --argjson warm "$USAGE_MODE_WARMUP" --argjson hold "$USAGE_MODE_HOLD" --argjson stuck "$USAGE_MODE_STUCK" --argjson prev "$prev" --argjson d "$day" --argjson w "$week" \
    '{now: $now, hyst: $hyst, warm: $warm, hold: $hold, stuck: $stuck, prev: $prev, windows: [$d, $w]}' | um-compute) || { echo GREEN; return 0; }
  if [ "$write" = 1 ] && [ -n "$state" ]; then
    (
      umask 077
      mkdir -p "$(dirname "$state")" 2>/dev/null || exit 0
      # a window without a reading keeps its saved entry until that window's reset
      jq -c --argjson prev "$prev" --argjson now "$now" \
        '($prev | with_entries(select((.value | type) == "object" and (.value.resets // 0) > $now)))
         + ([.windows[] | select(.known) | {key: .label, value: {colour, resets, clear, used, dropped}}] | from_entries)' <<<"$out" >"$state.tmp.$$" 2>/dev/null \
        && mv -f "$state.tmp.$$" "$state" 2>/dev/null || command rm -f "$state.tmp.$$" 2>/dev/null
    ) || true
  fi
  case "$fmt" in json | explain) out=$(um-mark-no-limit "$out" "$day" "$week") ;; esac
  case "$fmt" in
    json) printf '%s\n' "$out" ;;
    explain)
      jq -r --arg dop "$(um-dop-of "$(jq -r .mode <<<"$out")")" --argjson now "$now" \
        'def when: if (strflocaltime("%F")) == ($now | strflocaltime("%F")) then strflocaltime("%H:%M") else strflocaltime("%m-%d %H:%M") end;
         .mode, "DOP \($dop)", (.windows[] | if .known then "\(.label): used \(.used)% rate \(.rate_pct_h)%/h \(if .runout_h == null then "no runout before the reset" else "runs out in \(.runout_h)h" end) marker cell \(.cell) (p \(.p)) fill \(.fill) \(.colour)"
           + (if .since == null then "" else " · \(.label | ascii_downcase) reading unchanged since \(.since | when)" + (if .stuck then ", although requests were made" else "" end) end)
         else "\(.label): \(if .unlimited then "no limit on this plan" else "-- unknown, no live window" end), \(.colour)" end)' <<<"$out" ;;
    display) jq -r '.mode | (if . == "RED" then "🔴 " elif . == "AMBER" then "🟡 " else "🟢 " end) + .' <<<"$out" ;;
    *) jq -r '.mode' <<<"$out" ;;
  esac
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  usage-mode "$@"
fi
