#!/usr/bin/env bash
# Latest subscription rate-limit snapshot for the autopilot (T20261124-168446). Only the HUD mod sees the engine's
# rate limits (the status-line `rate_limits` object), so it writes them here after each refresh and any other script
# can read them back. Local file only, no network, no secrets: percentages, reset times and the times of the readings.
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
#   {"version":1,"written_at":<epoch s>,"five_hour":{"used_percentage":23.5,"resets_at":1738425600,
#    "as_of":<epoch s>,"changed_at":<epoch s>},"seven_day":{...}}
# Field names and units follow the status-line docs: used_percentage 0-100, resets_at Unix epoch seconds. A window the
# engine did not report (API-key login, older version, one window missing) is simply absent, never null.
#
# Which reading wins (T20261229-272826). Several sessions share the file and an idle one holds older numbers, while the
# provider may set a window back at any time, with the same reset time or another. So the number says nothing about its
# age: the writer does. Each window on stdin may carry "as_of", the time a response last brought or confirmed that
# reading (the HUD mod: a changed number, a window that appeared, or a session cost that grew); absent means just now,
# 0 means unknown (a reading found already there). The reading with the newest `as_of` wins, so an idle session's
# repeat is never news. One of unknown age only fills an empty or expired window; two of unknown age (and two of the
# same second) keep the later reset time, then the higher percent. `written_at` is when the file was written.
# Extra fields of a window: `changed_at` when its number last changed; `busy_s` seconds of responses since that
# confirmed the same number or did not report the window (each gap counts for ten minutes at the most, so a night adds
# no more than that), `missed_at` the newest of those that did not report it;
# `dropped_at` / `dropped_to` when and to what it last fell by more than one point inside one reset time (usage-mode.sh
# counts the rate from there). A file from an older version has none of these: its reading has unknown age. A stored
# field that is not a number, or a time ahead of the clock, is left out. A session still running an older plugin writes
# by its own old rule until it is restarted.
#
# Snapshot log (T20261214-795038): `write` also appends ONE sample of the five-hour window per 15-minute slot to
# <cache dir>/rate-history.jsonl, one line each, {"t":<slot start epoch s>,"u":<percent used>,"r":<resets_at>}: the
# accepted reading, when this write reports that window. The first sample of a slot wins, except that a fall of more
# than one point replaces it. Mode 600, numbers only. Retention 3 days and a 64 KiB cap (oldest lines dropped first), applied on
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
# and goes stale by its own written_at. Writers take turns under a mkdir lock; after HUD_RATE_LOCK_TRIES x 50 ms
# (default 40) a write is dropped (the next one comes within a minute). read: exit 0 and the JSON on stdout, with windows whose resets_at has passed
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
  local dir now body input
  input=$(cat)
  dir=$(_hrc-dir) || return 0
  command -v jq >/dev/null 2>&1 || return 0
  now=$(_hrc-now)
  # nothing to write: leave no directory behind
  jq -e '[.five_hour?, .seven_day?] | any(type == "object" and (.used_percentage | type) == "number")' <<<"$input" >/dev/null 2>&1 || return 0
  body=$(
    umask 077
    mkdir -p "$dir" 2>/dev/null || exit 0
    _hrc-lock "$dir/rate-limits.lock" || exit 0
    trap 'rmdir "$dir/rate-limits.lock" 2>/dev/null' EXIT
    _hrc-merge "$dir/rate-limits.json" "$input" "$now"
  )
  [ -n "$body" ] || return 0
  hud-rate-history-append "$body" "$input"
  return 0
}

# _hrc-lock DIR: take the mkdir lock, waiting a moment for another writer; a lock older than a minute is a dead writer's
# (integer -mmin: BSD find rejects fractions).
_hrc-lock() {
  local lock="$1" i=0 tries="${HUD_RATE_LOCK_TRIES:-40}"
  if [ -d "$lock" ] && [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rmdir "$lock" 2>/dev/null || true; fi
  until mkdir "$lock" 2>/dev/null; do
    i=$(( i + 1 ))
    [ "$i" -lt "$tries" ] || return 1
    sleep 0.05
  done
}

# _hrc-merge FILE INPUT NOW: the new readings into FILE (see "Which reading wins" above), replaced atomically; prints the
# new body. Call it under the lock. Prints nothing when there is nothing to write.
_hrc-merge() {
  local file="$1" input="$2" now="$3" old body tmp
  old='{}'
  [ -r "$file" ] && old=$(jq -c -s 'if (.[0] | type) == "object" then .[0] else {} end' "$file" 2>/dev/null) || true
  [ -n "$old" ] || old='{}'
  body=$(jq -c --argjson now "$now" --argjson old "$old" '
    def num: type == "number";
    def win($w): if ($w | type) == "object"
      then ($w | if (.used_percentage | num) and .used_percentage >= 0 and .used_percentage <= 100
        then {used_percentage: .used_percentage}
             + (if (.resets_at | num) and .resets_at > 0 then {resets_at: .resets_at} else {} end)
             + {as_of: (if (.as_of | num) and .as_of >= 0 then ([.as_of, $now] | min) else $now end)}
        else empty end)
      else empty end;
    def valid($o): ($o | type) == "object" and ($o.used_percentage | num);
    # What the file holds is checked too: a field that is not a number, or a time ahead of the clock, is left out, so it
    # never blocks a new reading.
    def past($v): ($v | num) and $v >= 0 and $v <= $now + 60;
    def stored($o): if valid($o) and $o.used_percentage >= 0 and $o.used_percentage <= 100
      then $o | {used_percentage}
        + (if (.resets_at | num) and .resets_at > 0 then {resets_at} else {} end)
        + (if past(.as_of) then {as_of} else {} end)
        + (if past(.changed_at) then {changed_at} else {} end)
        + (if (.busy_s | num) and .busy_s >= 0 then {busy_s} else {} end)
        + (if past(.missed_at) then {missed_at} else {} end)
        + (if past(.dropped_at) and (.dropped_to | num) then {dropped_at, dropped_to} else {} end)
      else null end;
    def asof($o): if ($o.as_of | num) then $o.as_of else 0 end;
    def live($o): valid($o) and (($o.resets_at // ($now + 1)) > $now);
    def same($a; $b): ((($a.resets_at // 0) - ($b.resets_at // 0)) | fabs) <= 60;
    def takes($o; $n):
      if (live($o) | not) then true
      elif ($n.resets_at // ($now + 1)) <= $now then false
      elif $n.as_of != asof($o) then $n.as_of > asof($o)
      elif same($o; $n) then $n.used_percentage >= $o.used_percentage
      else ($n.resets_at // 0) > ($o.resets_at // 0) end;
    # $seen: when the newest response of this write was read. A window it did not report has stayed unchanged through it.
    def merge($o; $n; $seen):
      if $n == null then
        (if $o != null and live($o) and asof($o) > 0 and $seen > ($o.missed_at // asof($o))
         then $o + {busy_s: (($o.busy_s // 0) + ([$seen - ($o.missed_at // asof($o)), 600] | min)), missed_at: $seen} else $o end)
      elif (takes($o; $n) | not) then $o
      else (live($o) and same($o; $n)) as $cont
        | (if $n.as_of > 0 then $n.as_of else $now end) as $t
        | ($cont and $o.used_percentage == $n.used_percentage) as $still
        | (if $still and asof($o) > 0 then ($o.busy_s // 0) + ([([$n.as_of - ($o.missed_at // asof($o)), 0] | max), 600] | min) else 0 end) as $busy
        | $n + {changed_at: (if $still then ($o.changed_at // $t) else $t end)}
          + (if $busy > 0 then {busy_s: $busy} else {} end)
          # kept while the reading is only repeated, or the same busy time would be counted again
          + (if $still and ($o.missed_at // 0) > $n.as_of then {missed_at: $o.missed_at} else {} end)
          + (if $cont and ($o.used_percentage - $n.used_percentage) > 1 then {dropped_at: $t, dropped_to: $n.used_percentage}
             elif $cont and ($o.dropped_at | num) then {dropped_at: $o.dropped_at, dropped_to: $o.dropped_to}
             else {} end)
      end;
    (first(win(.five_hour)) // null) as $f | (first(win(.seven_day)) // null) as $s
    | if ($f == null and $s == null) then empty
      else ([$f, $s] | map(select(. != null) | .as_of) | max) as $seen
           | merge(stored($old.five_hour); $f; $seen) as $pf | merge(stored($old.seven_day); $s; $seen) as $ps
           | {version: 1, written_at: $now}
             + (if $pf != null then {five_hour: $pf} else {} end)
             + (if $ps != null then {seven_day: $ps} else {} end) end' <<<"$input" 2>/dev/null) || return 0
  [ -n "$body" ] || return 0
  tmp=$(mktemp "${file%.json}.XXXXXX" 2>/dev/null) || return 0
  if printf '%s\n' "$body" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$file" 2>/dev/null; then
    printf '%s\n' "$body"
  else
    command rm -f "$tmp" 2>/dev/null
  fi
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
  # The sample is the accepted reading ($body), and only when this write reports that window ($input): one carried over
  # from the file is not a live reading.
  sample=$(jq -r --arg w "$win" --argjson now "$now" --argjson b "$body" '.[$w] as $n
    | select(($n | type) == "object" and ($n.used_percentage | type) == "number" and $n.used_percentage >= 0 and $n.used_percentage <= 100
             and ($n.resets_at | type) == "number" and $n.resets_at > $now)
    | $b[$w] as $m
    | select(($m | type) == "object" and ($m.resets_at | type) == "number" and $m.resets_at > $now)
    | "\($m.used_percentage) \($m.resets_at)"' <<<"$input" 2>/dev/null) || return 0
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
    # because the old window already has one in this slot. A set back (more than one point down) replaces the slot's sample.
    local mine='(type == "object" and .t == $s and (.r | type) == "number" and ((if .r > $r then .r - $r else $r - .r end) <= 60))' had=""
    [ -s "$file" ] && had=$(jq -cR --argjson s "$slot" --argjson r "$resets" "fromjson? | select($mine) | .u" "$file" 2>/dev/null | tail -n 1)
    if [ -n "$had" ] && ! jq -en --argjson a "$had" --argjson u "$used" '$a - $u > 1' >/dev/null 2>&1; then exit 0; fi
    tmp=$(mktemp "$dir/$stem.XXXXXX" 2>/dev/null) || exit 0
    {
      [ -r "$file" ] && jq -cR --argjson cut "$(( now - keep_sec ))" --argjson s "$slot" --argjson r "$resets" \
        "fromjson? | select(type == \"object\" and (.t | type) == \"number\" and .t >= \$cut and ($mine | not))" "$file" 2>/dev/null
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
