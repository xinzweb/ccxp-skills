#!/usr/bin/env bash
# Latest subscription rate-limit snapshot for the autopilot (T20261124-168446). Only the HUD mod sees the engine's
# rate limits (the status-line `rate_limits` object), so it writes them here after each refresh and any other script
# can read them back. Local file only, no network, no secrets: percentages, reset times and the write time.
#
#   hud-rate-cache.sh write            stdin: {"five_hour":{"used_percentage":N,"resets_at":E},"seven_day":{...}}
#   hud-rate-cache.sh read [--max-age SECONDS]
#   hud-rate-cache.sh path
#   hud-rate-cache.sh history RESETS_AT        the usage samples of the live 5-hour window, as JSON (below)
#   hud-rate-cache.sh history-week RESETS_AT   the same for the live 7-day window
#   hud-rate-cache.sh rounds                   the newest 5-hour windows the log holds, with their samples (below)
#   hud-rate-cache.sh rounds-week              the same for the 7-day log
#
# File: <cache dir>/rate-limits.json, the cache dir being $CCXP_HUD_CACHE_DIR or <profile>/state/hud-cache. Mode 600,
# replaced atomically (temp file, then rename), so a reader never sees half a file.
#   {"version":1,"written_at":<epoch s>,"five_hour":{"used_percentage":23.5,"resets_at":1738425600},"seven_day":{...}}
# Field names and units follow the status-line docs: used_percentage 0-100, resets_at Unix epoch seconds. A window the
# engine did not report (API-key login, older version, one window missing) is simply absent, never null.
#
# Snapshot log (T20261214-795038): `write` also appends ONE sample of the five-hour window per 15-minute slot to
# <cache dir>/rate-history.jsonl, one line each, {"t":<slot start epoch s>,"u":<percent used>,"r":<resets_at>}. The first
# sample of a slot wins. Mode 600, numbers only. Retention 3 days and a 64 KiB cap (oldest lines dropped first), applied on
# write; the file is rebuilt under a mkdir lock (a busy lock skips the sample, never waits) and renamed into place. It never
# breaks the caller: no cache dir, no jq, a stuck lock or a full disk all exit 0 silently. `history RESETS_AT` prints
# [{"t":..,"u":..}, ...] (oldest first) for the samples whose `r` is within 60 s of RESETS_AT; nothing at all (exit 0) when
# there are none. History starts when logging starts: the strip has gaps until samples accrue.
#
# Weekly log (T20261214-821921): the seven-day window goes to the sibling <cache dir>/rate-history-week.jsonl, same line
# shape, one sample per 1-hour slot, retention 15 days (the live window plus the whole one before it, so there is a last-week
# strip; 8 days before T20261217-360919), same cap and rules; `history-week` reads it.
# A sibling file, not extra lines: a session still running an older plugin rewrites rate-history.jsonl with its 3-day cutoff.
# (A session still running a plugin older than T20261217-360919 also cuts the weekly file back to 8 days.)
#
# Rounds (T20261217-360919): one log holds several windows, told apart by their reset time `r` (successive windows differ by
# at least the window length). `rounds` / `rounds-week` print the newest 3 as [{"r":<reset>,"s":[{"t":..,"u":..},..]},..],
# newest first, samples oldest first; lines whose `r` is within 60 s of each other are one window. The log keeps a slot's
# FIRST sample, so the window that rate-limits.json holds also carries its newer percent as `u`. Nothing (exit 0) when
# there are none. The HUD draws the previous window behind the current one, and keeps a window the engine no longer reports.
#
# write: nothing valid on stdin (no window with a numeric percentage) means no write and exit 0; an older file is kept
# and goes stale by its own written_at. read: exit 0 and the JSON on stdout, with windows whose resets_at has passed
# removed; 1 no usable file; 2 older than --max-age; 3 no live window left. HUD_RATE_NOW is the test clock.

_HRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
[ -r "$_HRC_DIR/../../_session/profile-dir.sh" ] && . "$_HRC_DIR/../../_session/profile-dir.sh"

_HRC_HIST_KEEP_SEC=$(( 3 * 86400 ))
_HRC_HIST_MAX_BYTES=65536
_HRC_SLOT_SEC=900
_HRC_WEEK_KEEP_SEC=$(( 15 * 86400 ))
_HRC_WEEK_SLOT_SEC=3600

_hrc-now() { printf '%s' "${HUD_RATE_NOW:-$(date +%s)}"; }

_hrc-dir() {
  local d="${CCXP_HUD_CACHE_DIR:-}"
  [ -n "$d" ] || { [ -n "${CCXP_PROFILE_DIR:-}" ] && d="$CCXP_PROFILE_DIR/state/hud-cache"; }
  [ -n "$d" ] || return 1
  printf '%s' "$d"
}

hud-rate-cache-path() {
  local d
  d=$(_hrc-dir) || return 1
  printf '%s/rate-limits.json' "$d"
}

# stdin: the windows object -> the file. Untrusted input: only numbers survive.
hud-rate-cache-write() {
  local dir file now body tmp old input
  input=$(cat)
  dir=$(_hrc-dir) || return 0
  file="$dir/rate-limits.json"
  now=$(_hrc-now)
  old='{}'
  [ -r "$file" ] && old=$(jq -c -s 'if (.[0] | type) == "object" then .[0] else {} end' "$file" 2>/dev/null) || true
  [ -n "$old" ] || old='{}'
  body=$(jq -c --argjson now "$now" --argjson old "$old" '
    def win($w): if ($w | type) == "object"
      then ($w | if (.used_percentage | type) == "number" and .used_percentage >= 0 and .used_percentage <= 100
        then {used_percentage: .used_percentage}
             + (if (.resets_at | type) == "number" and .resets_at > 0 then {resets_at: .resets_at} else {} end)
        else empty end)
      else empty end;
    def valid($o): ($o | type) == "object" and ($o.used_percentage | type) == "number";
    # Several sessions share the file and an idle one may hold older numbers: within one window usage only grows and a
    # later reset time is a newer window, so keep whichever of old and new is the newer truth. An expired old window
    # always loses; a window the new snapshot lacks is carried over from the old file (readers drop it once it expires).
    def newer($o; $n):
      if (valid($o) | not) or (($o.resets_at // ($now + 1)) <= $now) then $n
      elif ($o.resets_at // 0) > ($n.resets_at // 0) then $o
      elif ($o.resets_at // 0) == ($n.resets_at // 0) and $o.used_percentage > $n.used_percentage then $o
      else $n end;
    def pick($o; $n): if $n != null then newer($o; $n) elif valid($o) then $o else null end;
    (first(win(.five_hour)) // null) as $f | (first(win(.seven_day)) // null) as $s
    | if ($f == null and $s == null) then empty
      else pick($old.five_hour; $f) as $pf | pick($old.seven_day; $s) as $ps
           | {version: 1, written_at: $now}
             + (if $pf != null then {five_hour: $pf} else {} end)
             + (if $ps != null then {seven_day: $ps} else {} end) end' <<<"$input" 2>/dev/null) || return 0
  [ -n "$body" ] || return 0
  (
    umask 077
    mkdir -p "$dir" 2>/dev/null || exit 0
    tmp=$(mktemp "$dir/rate-limits.XXXXXX" 2>/dev/null) || exit 0
    if printf '%s\n' "$body" > "$tmp" && chmod 600 "$tmp"; then
      mv -f "$tmp" "$file" 2>/dev/null || command rm -f "$tmp" 2>/dev/null
    else
      command rm -f "$tmp" 2>/dev/null
    fi
  )
  hud-rate-history-append "$body" "$input"
  return 0
}

# $1: the merged snapshot body; $2: the raw input of this write (a window it lacks logs nothing). Appends the sample of
# the current slot to each window's log (see the header); never fails the caller.
hud-rate-history-append() {
  local body="$1" input="${2:-}"
  _hrc-log-sample five_hour rate-history "$_HRC_SLOT_SEC" "$_HRC_HIST_KEEP_SEC" "$body" "$input"
  _hrc-log-sample seven_day rate-history-week "$_HRC_WEEK_SLOT_SEC" "$_HRC_WEEK_KEEP_SEC" "$body" "$input"
  return 0
}

# _hrc-log-sample WINDOW STEM SLOT_SEC KEEP_SEC BODY INPUT: one window's sample into <cache dir>/STEM.jsonl.
_hrc-log-sample() {
  local win="$1" stem="$2" slot_sec="$3" keep_sec="$4" body="$5" input="${6:-}" dir file lock now slot sample used resets
  command -v jq >/dev/null 2>&1 || return 0
  dir=$(_hrc-dir) || return 0
  file="$dir/$stem.jsonl"
  lock="$dir/$stem.lock"
  now=$(_hrc-now); now=${now%.*}
  [[ "$now" =~ ^[0-9]+$ ]] || return 0
  slot=$(( now / slot_sec * slot_sec ))
  # The sample is the reading the engine just sent ($input): `body` may keep an older file's window (a later reset time, e.g. after an
  # account switch), which is not live. Only within the same window does the body's higher percent win over an idle session's.
  sample=$(jq -r --arg w "$win" --argjson now "$now" --argjson b "$body" '.[$w] as $n
    | select(($n | type) == "object" and ($n.used_percentage | type) == "number" and $n.used_percentage >= 0 and $n.used_percentage <= 100
             and ($n.resets_at | type) == "number" and $n.resets_at > $now)
    | $b[$w] as $m
    | "\(if $m != null and $m.resets_at == $n.resets_at and $m.used_percentage > $n.used_percentage then $m.used_percentage else $n.used_percentage end) \($n.resets_at)"' <<<"$input" 2>/dev/null) || return 0
  [ -n "$sample" ] || return 0
  used=${sample%% *}; resets=${sample#* }
  (
    umask 077
    mkdir -p "$dir" 2>/dev/null || exit 0
    # A lock older than a minute is a dead writer (integer -mmin: BSD find rejects fractions).
    if [ -d "$lock" ] && [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rmdir "$lock" 2>/dev/null || true; fi
    mkdir "$lock" 2>/dev/null || exit 0   # busy: skip this sample, never wait
    trap 'rmdir "$lock" 2>/dev/null' EXIT
    # One sample per slot AND window (same reset time, 60 s tolerance as `history`): a new window's first sample is not dropped
    # because the old window already has one in this slot.
    if [ -s "$file" ] && jq -cR --argjson s "$slot" --argjson r "$resets" 'fromjson? | select(type == "object" and .t == $s and (.r | type) == "number" and ((if .r > $r then .r - $r else $r - .r end) <= 60))' "$file" 2>/dev/null | grep -q .; then exit 0; fi
    tmp=$(mktemp "$dir/$stem.XXXXXX" 2>/dev/null) || exit 0
    {
      [ -r "$file" ] && jq -cR --argjson cut "$(( now - keep_sec ))" 'fromjson? | select(type == "object" and (.t | type) == "number" and .t >= $cut)' "$file" 2>/dev/null
      jq -nc --argjson t "$slot" --argjson u "$used" --argjson r "$resets" '{t: $t, u: $u, r: $r}' 2>/dev/null
    } > "$tmp" 2>/dev/null
    if [ "$(wc -c < "$tmp" 2>/dev/null | tr -d ' ')" -gt "$_HRC_HIST_MAX_BYTES" ] 2>/dev/null; then
      # over the cap: keep the newest bytes, then drop the (possibly cut) first line
      tail -c "$_HRC_HIST_MAX_BYTES" "$tmp" 2>/dev/null | tail -n +2 > "$tmp.cap" 2>/dev/null && mv -f "$tmp.cap" "$tmp" 2>/dev/null
    fi
    if [ -s "$tmp" ] && chmod 600 "$tmp" 2>/dev/null; then
      mv -f "$tmp" "$file" 2>/dev/null || command rm -f "$tmp" 2>/dev/null
    else
      command rm -f "$tmp" "$tmp.cap" 2>/dev/null
    fi
  )
  return 0
}

# $1: the log's file stem; $2: a reset time (epoch seconds). The window's samples as JSON, oldest first; nothing when there are none.
hud-rate-history-read() {
  local stem="$1" resets="${2:-}" dir file out
  [[ "$resets" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "usage: hud-rate-cache.sh history|history-week RESETS_AT (epoch seconds)" >&2; return 64; }
  command -v jq >/dev/null 2>&1 || return 0
  dir=$(_hrc-dir) || return 0
  file="$dir/$stem.jsonl"
  [ -r "$file" ] || return 0
  out=$(jq -csR --argjson r "$resets" '[split("\n")[] | fromjson? | select(type == "object" and (.t | type) == "number" and (.u | type) == "number" and (.r | type) == "number" and ((if .r > $r then .r - $r else $r - .r end) <= 60)) | {t, u}] | sort_by(.t)' "$file" 2>/dev/null) || return 0
  [ -n "$out" ] && [ "$out" != "[]" ] || return 0
  printf '%s\n' "$out"
}

# $1: the log's file stem; $2: its window key in rate-limits.json. The newest windows of the log with their samples (see the
# header); nothing when there are none.
hud-rate-rounds-read() {
  local stem="$1" win="$2" dir file out last
  command -v jq >/dev/null 2>&1 || return 0
  dir=$(_hrc-dir) || return 0
  file="$dir/$stem.jsonl"
  [ -r "$file" ] || return 0
  out=$(jq -csR '[split("\n")[] | fromjson? | select(type == "object" and (.t | type) == "number" and (.u | type) == "number" and (.r | type) == "number")]
    | sort_by(.r)
    | reduce .[] as $x ([]; if length > 0 and ($x.r - .[-1].r) <= 60 then .[-1].r = $x.r | .[-1].s += [{t: $x.t, u: $x.u}] else . + [{r: $x.r, s: [{t: $x.t, u: $x.u}]}] end)
    | reverse | .[:3] | map(.s |= sort_by(.t))' "$file" 2>/dev/null) || return 0
  [ -n "$out" ] && [ "$out" != "[]" ] || return 0
  # best effort: an unreadable or odd snapshot leaves the log's answer as it is
  last=$(jq -c --arg w "$win" '.[$w] | select((.used_percentage | type) == "number" and (.resets_at | type) == "number")' "$dir/rate-limits.json" 2>/dev/null) || last=""
  if [ -n "$last" ]; then
    out=$(jq -c --argjson l "$last" 'map(if ((.r - $l.resets_at) | if . < 0 then -. else . end) <= 60 then . + {u: $l.used_percentage} else . end)' <<<"$out" 2>/dev/null) || return 0
  fi
  printf '%s\n' "$out"
}

hud-rate-cache-read() {
  local max="" file now out at
  while [ $# -gt 0 ]; do
    case "$1" in
      --max-age)
        [ $# -ge 2 ] || { echo "hud-rate-cache read: --max-age needs whole seconds" >&2; return 64; }
        max="$2"; shift 2 ;;
      *) echo "hud-rate-cache read: unknown argument: $1" >&2; return 64 ;;
    esac
  done
  [ -z "$max" ] || [[ "$max" =~ ^[0-9]+$ ]] || { echo "hud-rate-cache read: --max-age needs whole seconds" >&2; return 64; }
  file=$(hud-rate-cache-path) || return 1
  [ -r "$file" ] || return 1
  now=$(_hrc-now)
  at=$(jq -r 'if (.version == 1 and (.written_at | type) == "number") then .written_at else empty end' "$file" 2>/dev/null) || return 1
  [ -n "$at" ] || return 1
  if [ -n "$max" ] && [ $(( now - ${at%.*} )) -gt "$max" ]; then return 2; fi
  out=$(jq -c --argjson now "$now" '
    def live: select((.resets_at // null) == null or .resets_at > $now);
    . as $r | {version, written_at}
    + (if ($r.five_hour | type) == "object" then (first($r.five_hour | live | {five_hour: .}) // {}) else {} end)
    + (if ($r.seven_day | type) == "object" then (first($r.seven_day | live | {seven_day: .}) // {}) else {} end)' "$file" 2>/dev/null) || return 1
  printf '%s' "$out" | jq -e 'has("five_hour") or has("seven_day")' >/dev/null 2>&1 || return 3
  printf '%s\n' "$out"
}

hud-rate-cache() {
  local cmd="${1:-}"
  [ $# -eq 0 ] || shift
  case "$cmd" in
    write) hud-rate-cache-write ;;
    read) hud-rate-cache-read "$@" ;;
    path) hud-rate-cache-path ;;
    history) hud-rate-history-read rate-history "$@" ;;
    history-week) hud-rate-history-read rate-history-week "$@" ;;
    rounds) hud-rate-rounds-read rate-history five_hour ;;
    rounds-week) hud-rate-rounds-read rate-history-week seven_day ;;
    *) echo "usage: hud-rate-cache.sh write | read [--max-age SECONDS] | path | history RESETS_AT | history-week RESETS_AT | rounds | rounds-week" >&2; return 64 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  hud-rate-cache "$@"
fi
