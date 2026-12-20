#!/usr/bin/env bash
# Cross-account bus data for the ccxp-hud band (hud-data.sh sources this). Local files only, no network, no lock.
#
# hud-bus-json <plugin_root> <enabled 1|0> [session_id]
#   prints {"setup":true,"name","label","profile","owner","clash","unread","from","sent","received","delivered","queued","queued_late","window_days",
#           "truncated","address","sessions","others":[{"name","seen"}]} or "null".
#
# `unread`/`from` come live from `_bus/bus.sh status --json` (a size comparison, so a read clears the cell at once); the rest
# from `_bus/bus.sh info --json` (a bounded count over the mailbox files), cached for CCXP_HUD_BUS_TTL seconds (default 15,
# 0 disables) in $CCXP_HUD_CACHE_DIR (default <profile>/state/hud-cache), keyed by profile folder and session id because `owner`
# depends on the session. "null" (no cell) when: disabled (`bus` out of the HUD fields), this plugin has no _bus/bus.sh or no
# `info` (older copy), the profile is not set up (no config, never registered), the bus is unsafe, or anything fails. The answer
# is untrusted: only plain names, whole counts, an owner word and ISO times survive, so no terminal escape and never note text.

hud-bus-info() { # <root> <session_id> -> info JSON on stdout (cached), empty when unavailable
  local root="$1" sid="$2" ttl="${CCXP_HUD_BUS_TTL:-15}" slot cdir="${CCXP_HUD_CACHE_DIR:-${CCXP_PROFILE_DIR:-}/state/hud-cache}" key f now m out
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl=15
  now=$(date +%s)
  key=$(printf '%s|%s' "${CCXP_PROFILE_DIR:-${CLAUDE_CONFIG_DIR:-}}" "$sid" | cksum | awk '{print $1}')
  f="$cdir/bus-info-$key"
  # Isolation on (T20261212-303878): the cache is a file in this session's slot (carries the slot, survives /clear).
  if [ -z "${CCXP_HUD_CACHE_DIR:-}" ] && declare -F sl-slot-dir >/dev/null 2>&1 && slot=$(sl-slot-dir "$sid"); then cdir="$slot"; f="$slot/hud-bus-info"; fi
  if [ "$ttl" -gt 0 ] && [ -r "$f" ]; then
    m=$(head -n 1 "$f" 2>/dev/null)
    if [[ "$m" =~ ^[0-9]+$ ]] && [ $(( now - m )) -ge 0 ] && [ $(( now - m )) -lt "$ttl" ]; then tail -n +2 "$f"; return 0; fi
  fi
  out=$(CCXP_BUS_SESSION="$sid" bash "$root/_bus/bus.sh" info --json 2>/dev/null </dev/null) || out=""
  if [ "$ttl" -gt 0 ] && [ -n "$out" ]; then
    { mkdir -p "$cdir" && printf '%s\n%s\n' "$now" "$out" > "$f.$$" && mv "$f.$$" "$f"; } 2>/dev/null || rm -f "$f.$$" 2>/dev/null || true
  fi
  printf '%s' "$out"
}

hud-bus-json() {
  local root="$1" enabled="${2:-1}" sid="${3:-}" info st
  [ "$enabled" = 1 ] || { printf 'null'; return 0; }
  [ -r "$root/_bus/bus.sh" ] || { printf 'null'; return 0; }
  [[ "$sid" =~ ^[A-Za-z0-9:._-]{0,80}$ ]] || sid=""
  info=$(hud-bus-info "$root" "$sid") || info=""
  [ -n "$info" ] || { printf 'null'; return 0; }
  st=$(CCXP_BUS_SESSION="$sid" bash "$root/_bus/bus.sh" status --json 2>/dev/null </dev/null) || st=""
  [ -n "$st" ] || st='{"unread":0,"from":""}'
  jq -cn --argjson i "$info" --argjson s "$st" '
    def ok($re): strings | select((contains("\n") | not) and test($re));   # jq`s $ also matches before a trailing newline
    def nm: ok("^[a-z0-9-]{1,32}$");
    def cnt: numbers | select(. >= 0) | floor | if . > 999999 then 999999 else . end;
    def iso: ok("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$");
    (($i.name | nm) // null) as $name
    | if $name == null then null else
      {setup: true, name: $name,
       label: (($i.label | ok("^[A-Za-z0-9 ._-]{1,40}$")) // $name),
       profile: (($i.profile | ok("^[A-Za-z0-9._-]{1,64}$")) // ""),
       owner: (($i.owner | strings | select(. == "me" or . == "other" or . == "live" or . == "none" or . == "unknown")) // "unknown"),
       clash: (if $i.clash == true then true elif $i.clash == false then false else null end),
       unread: (($s.unread | cnt) // 0), from: (($s.from | nm) // ""),
       sent: (($i.sent | cnt) // 0), received: (($i.received | cnt) // 0),
       delivered: (($i.delivered | cnt) // 0), queued: (($i.queued | cnt) // 0), queued_late: (($i.queued_late | cnt) // 0),
       window_days: (($i.window_days | cnt) // 14), truncated: ($i.truncated == true),
       address: (($i.address | ok("^[a-z0-9-]{1,32}(/[a-z0-9-]{1,32})?$")) // $name),
       sessions: ([($i.sessions // [])[]? | select(type == "object" and .live == true)] | length),
       others: ([($i.others // [])[]? | select(type == "object") | {name: (.name | nm), seen: ((.seen | iso) // "")} + (if .alive == true or .alive == false then {alive: .alive} else {} end) | select(.name != null)] | .[:8])}
      end' 2>/dev/null || printf 'null'
}
