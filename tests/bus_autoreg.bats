#!/usr/bin/env bats
# Self-registration of ccx sessions on the bus (T20261213-381954): the SessionStart hook creates the profile's bus config and registers the
# session when CCXP_VIA_CCX=1 is set; plain sessions stay inert. Temp bus root, fake profile folders, sleep processes as fake claude pids;
# never the owner's real profile or ~/.ccxp.

load test_helper

BUS="$REPO_ROOT/_bus/bus.sh"

setup_file() {
  export BATS_NO_PARALLELIZE_WITHIN_FILE=true
}

setup() {
  umask 077
  export CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/bus"
  export HOME="$BATS_TEST_TMPDIR/h"
  P="$BATS_TEST_TMPDIR/profiles"
  mkdir -p "$HOME" "$P/.claude-home" "$P/.claude-work" "$BATS_TEST_TMPDIR/pointer" "$BATS_TEST_TMPDIR/ccxp-skills" "$BATS_TEST_TMPDIR/alpha"
  export NOW=2026-12-14T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR CCXP_LEDGER_FILE CCXP_VIA_CCX CCXP_BUS_AUTO
  VIA=1
  sleep 300 >/dev/null 2>&1 3>&- &  PA=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PC=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
}

teardown() { local p; for p in "${PA:-}" "${PB:-}" "${PC:-}" "${PW:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

# the marker for the next call: VIA=1 (default), VIA=unset (no variable), or any other value (0, empty, yes)
venv() { if [ "${VIA-1}" = unset ]; then echo "CCXP_NOPE=1"; else echo "CCXP_VIA_CCX=${VIA-1}"; fi; }
# hook <profile folder> <pid> <session id> <cwd> <bus args...>: the hook of that session (hook JSON on stdin)
hook() {
  local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"SessionStart"}' "$sid" "$cwd" \
    | env "$(venv)" CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/$a" bash "$BUS" "$@"
}
# cli <profile folder> <pid> <bus args...>: a plain command of the session whose process is <pid>
cli() { local a="$1" pid="$2"; shift 2; env "$(venv)" CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/$a" bash "$BUS" "$@"; }
as() { local a="$1"; shift; env "$(venv)" CLAUDE_CONFIG_DIR="$P/$a" bash "$BUS" "$@"; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
agents() { jq -r "$1" "$CCXP_BUS_ROOT/agents.json"; }
cfgf() { echo "$P/$1/ccxp-bus/config.json"; }
reg() { hook "$1" "$2" "$3" "$4" deliver --register; }

@test "marker set: the SessionStart hook on an unconfigured profile writes config.json and registers the session" {
  [ ! -e "$(cfgf .claude-home)" ]
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home","auto":true}' ]
  [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  run cli .claude-home "$PA" whoami
  [ "$status" -eq 0 ]; [ "$(echo "$output" | head -n 1)" = home/pointer ]
  run cli .claude-home "$PA" info
  [ "$(jq -r '.sessions[] | select(.session == "pointer") | .live' <<<"$output")" = true ]
}

@test "marker unset: an unconfigured profile stays inert (no config, no registry entry, no output)" {
  VIA=unset
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$(cfgf .claude-home)" ]; [ ! -e "$CCXP_BUS_ROOT" ]
  run cli .claude-home "$PA" whoami
  [ "$status" -eq 3 ]
}

@test "marker unset on a profile that was init-ed: registers and delivers exactly as before" {
  VIA=unset
  as .claude-home init --name home >/dev/null
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home"}' ]
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  VIA=1
  run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/alpha"
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,pointer ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home"}' ]
}

@test "profile name comes from the folder: .claude-home gives home, .claude-work gives work, .claude gives claude" {
  mkdir -p "$P/.claude"
  reg .claude-home "$PA" sa "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-work "$PW" sw "$BATS_TEST_TMPDIR/alpha" >/dev/null
  reg .claude "$PB" sb "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  [ "$(jq -r .name "$(cfgf .claude-home)")" = home ]
  [ "$(jq -r .name "$(cfgf .claude-work)")" = work ]
  [ "$(jq -r .name "$(cfgf .claude)")" = claude ]
  [ "$(agents 'keys | join(",")')" = claude,home,work ]
}

@test "an email-like folder name leaves the bus off with one warning and exit 0" {
  mkdir -p "$P/me@example.com"
  run reg me@example.com "$PA" sa "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]
  [[ "$(jq -r .systemMessage <<<"$output")" == "ccxp bus: off"* ]]
  [[ "$output" != *"example.com"* ]]
  [ ! -e "$P/me@example.com/ccxp-bus/config.json" ]
  run reg me@example.com "$PA" sa "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "the async watcher never swallows the warning: only the start hook speaks and sets the stamp" {
  mkdir -p "$P/me@example.com"
  run hook me@example.com "$PA" sa "$BATS_TEST_TMPDIR/pointer" watch
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$P/me@example.com/ccxp-bus/auto-warned" ]
  run hook me@example.com "$PA" sa "$BATS_TEST_TMPDIR/pointer" deliver
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run reg me@example.com "$PA" sa "$BATS_TEST_TMPDIR/pointer"
  [[ "$(jq -r .systemMessage <<<"$output")" == "ccxp bus: off"* ]]
}

@test "a name another profile uses leaves the bus off with one warning and exit 0" {
  mkdir -p "$P/.claude-other/ccxp-bus"
  printf '{"name":"home"}\n' > "$P/.claude-other/ccxp-bus/config.json"
  run reg .claude-home "$PA" sa "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]
  [[ "$(jq -r .systemMessage <<<"$output")" == *"already used by another profile"* ]]
  [ ! -e "$(cfgf .claude-home)" ]; [ ! -e "$CCXP_BUS_ROOT/agents.json" ]
  run reg .claude-home "$PA" sa "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "a second start (resume, hook run twice) changes neither config nor registry, except last_seen" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  c1="$(cat "$(cfgf .claude-home)")"
  r1="$(agents 'del(.. | .last_seen?)')"
  export NOW=2026-12-14T13:00:00Z
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run reg .claude-home "$PA" sess-a2 "$BATS_TEST_TMPDIR/pointer"   # /clear or resume: a new session id, same process
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(cat "$(cfgf .claude-home)")" = "$c1" ]
  [ "$(agents 'del(.. | .last_seen?) | del(.. | .session?)')" = "$(jq 'del(.. | .last_seen?) | del(.. | .session?)' <<<"$r1")" ]
  [ "$(agents '.home.sessions.pointer.last_seen')" = 2026-12-14T13:00:00Z ]
}

@test "auto config matrix: auto true with the marker unset is inert; auto false with the marker set is off; /bus init clears the flag" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  VIA=unset
  run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  run cli .claude-home "$PB" whoami
  [ "$status" -eq 3 ]
  run cli .claude-home "$PB" info
  [ -z "$output" ]
  VIA=1
  run as .claude-home init --off
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home","auto":false}' ]
  run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  run cli .claude-home "$PB" whoami
  [ "$status" -eq 3 ]
  # the owner takes over: init --name clears the flag, then every session registers, marker or not
  as .claude-home init --name home >/dev/null
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home"}' ]
  VIA=unset
  run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/alpha"
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,pointer ]
}

@test "name NEW on an auto config makes it the owner's: the flag is cleared and the profile is renamed" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  run as .claude-home name homebase
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"homebase"}' ]
  [ "$(agents 'keys | join(",")')" = homebase ]
}

@test "name with the current name also clears the auto flag" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  run as .claude-home name home
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home"}' ]
}

@test "the recorded process start time does not depend on the caller's TZ" {
  TZ=America/Chicago reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  TZ=America/Chicago reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  run env TZ=Asia/Tokyo CCXP_VIA_CCX=1 CCXP_BUS_SESSION_PID="$PA" CLAUDE_CONFIG_DIR="$P/.claude-home" bash "$BUS" peers --json
  [ "$(jq -r 'map(.session) | join(",")' <<<"$output")" = ccxp-skills,pointer ]
  TZ=Asia/Tokyo reg .claude-home "$PC" sess-c "$BATS_TEST_TMPDIR/alpha" >/dev/null   # a start hook in another TZ drops no live session
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,ccxp-skills,pointer ]
}

@test "init --off is refused on a config the owner made with init --name, and works on a fresh profile" {
  as .claude-home init --name home >/dev/null
  run as .claude-home init --off
  [ "$status" -eq 2 ]
  [ "$(jq -c . "$(cfgf .claude-home)")" = '{"name":"home"}' ]
  run as .claude-work init --off
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$(cfgf .claude-work)")" = '{"auto":false}' ]
  run reg .claude-work "$PW" sw "$BATS_TEST_TMPDIR/alpha"
  [ -z "$output" ]; [ ! -e "$CCXP_BUS_ROOT/agents.json" ]
  run as .claude-work init --off --name x
  [ "$status" -eq 2 ]
}

@test "only CCXP_VIA_CCX=1 counts as the marker: 0, empty and yes stay inert" {
  for v in 0 "" yes true 2; do
    VIA="$v"
    run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
    [ "$status" -eq 0 ]; [ -z "$output" ]
    [ ! -e "$(cfgf .claude-home)" ]; [ ! -e "$CCXP_BUS_ROOT" ]
  done
}

@test "an existing config is never renamed and keeps allow_from and retention_days" {
  mkdir -p "$P/.claude-home/ccxp-bus"
  printf '{"name":"mine","allow_from":["work"],"retention_days":3,"label":"Mine"}\n' > "$(cfgf .claude-home)"
  before="$(cat "$(cfgf .claude-home)")"
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(cat "$(cfgf .claude-home)")" = "$before" ]
  [ "$(agents '.mine.sessions | keys | join(",")')" = pointer ]
  # an auto config that gained keys keeps them too
  mkdir -p "$P/.claude-work/ccxp-bus"
  printf '{"name":"work","auto":true,"allow_from":["home"],"retention_days":5}\n' > "$(cfgf .claude-work)"
  before="$(cat "$(cfgf .claude-work)")"
  reg .claude-work "$PW" sw "$BATS_TEST_TMPDIR/alpha" >/dev/null
  [ "$(cat "$(cfgf .claude-work)")" = "$before" ]
}

@test "CCXP_BUS_AUTO=0 and init --off keep a fresh profile inert even with the marker set" {
  export CCXP_BUS_AUTO=0
  run reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$(cfgf .claude-home)" ]; [ ! -e "$CCXP_BUS_ROOT" ]
  unset CCXP_BUS_AUTO
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null   # on
  export CCXP_BUS_AUTO=0
  run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/alpha"            # an auto config counts as not configured while it is 0
  [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  run cli .claude-home "$PB" whoami
  [ "$status" -eq 3 ]
}

@test "two sessions of one profile reach each other with --to home/<anchor>; sending to one's own address is refused" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  run cli .claude-home "$PA" send --to home/ccxp-skills "hello from pointer"
  [ "$status" -eq 0 ]; [[ "$output" == queued* ]]
  run hook .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" deliver
  [[ "$(ctx <<<"$output")" == *"> hello from pointer"* ]]
  [[ "$(ctx <<<"$output")" == *'session="pointer"'* ]]
  run cli .claude-home "$PB" send --to home/ccxp-skills "to myself"
  [ "$status" -eq 2 ]; [[ "$output" == *"cannot send to yourself"* ]]
  run cli .claude-home "$PB" send --to home/pointer "and back"
  [ "$status" -eq 0 ]
}

@test "allow_from listing only other profiles still admits the own profile's sessions" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  as .claude-home init --name home >/dev/null
  jq '. + {allow_from: ["work"]}' "$(cfgf .claude-home)" > "$BATS_TEST_TMPDIR/c.json" && mv "$BATS_TEST_TMPDIR/c.json" "$(cfgf .claude-home)"
  cli .claude-home "$PA" send --to home/ccxp-skills "from my own profile" >/dev/null
  run hook .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" deliver
  [[ "$(ctx <<<"$output")" == *"> from my own profile"* ]]
  # a corrupt allow_from still admits nobody, the own profile included
  jq '.allow_from = "work"' "$(cfgf .claude-home)" > "$BATS_TEST_TMPDIR/c.json" && mv "$BATS_TEST_TMPDIR/c.json" "$(cfgf .claude-home)"
  cli .claude-home "$PA" send --to home/ccxp-skills "after corruption" >/dev/null
  run hook .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" deliver
  [ -z "$(ctx <<<"$output")" ]
}

@test "a dead session with no unread notes is dropped at registration; a live one and an unread mailbox stay" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  kill "$PB"; wait "$PB" 2>/dev/null || true
  reg .claude-home "$PC" sess-c "$BATS_TEST_TMPDIR/alpha" >/dev/null
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,pointer ]
  run cli .claude-home "$PA" send --to home/ccxp-skills "anyone there"
  [ "$status" -eq 3 ]; [[ "$output" == *"unknown recipient"* ]]
  # a dead session whose mailbox holds an unread note stays addressable, with the note
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  reg .claude-home "$PB" sess-b2 "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  cli .claude-home "$PA" send --to home/ccxp-skills "wait for me" >/dev/null
  kill "$PB"; wait "$PB" 2>/dev/null || true
  mkdir -p "$BATS_TEST_TMPDIR/zeta"; sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
  reg .claude-home "$PW" sess-w "$BATS_TEST_TMPDIR/zeta" >/dev/null
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,ccxp-skills,pointer,zeta ]
  run cli .claude-home "$PA" send --to home/ccxp-skills "second"
  [ "$status" -eq 0 ]
  # it registers again (a restart) and gets both notes
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  run hook .claude-home "$PB" sess-b3 "$BATS_TEST_TMPDIR/ccxp-skills" deliver --register
  [[ "$(ctx <<<"$output")" == *"> wait for me"* ]]; [[ "$(ctx <<<"$output")" == *"> second"* ]]
}

@test "a reused pid does not keep a dead entry alive" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  [ -n "$(agents '.home.sessions["ccxp-skills"].pid_start')" ]
  # the recorded start time differs from the live process's: the pid now belongs to something else
  jq '.home.sessions["ccxp-skills"].pid_start = "Mon Jan  1 00:00:00 1990"' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && cat "$BATS_TEST_TMPDIR/a.json" > "$CCXP_BUS_ROOT/agents.json"
  run cli .claude-home "$PA" peers --json
  [ "$(jq -r 'map(.session) | join(",")' <<<"$output")" = pointer ]
  reg .claude-home "$PC" sess-c "$BATS_TEST_TMPDIR/alpha" >/dev/null
  [ "$(agents '.home.sessions | keys | join(",")')" = alpha,pointer ]
}

@test "a reused pid with an unread note neither holds the anchor nor counts as live" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  cli .claude-home "$PA" send --to home/ccxp-skills "unread, so the entry stays" >/dev/null
  jq '.home.sessions["ccxp-skills"].pid_start = "Mon Jan  1 00:00:00 1990"' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && cat "$BATS_TEST_TMPDIR/a.json" > "$CCXP_BUS_ROOT/agents.json"
  # a new session on the same anchor takes it over (with the unread notes) instead of being refused
  export CCXP_BUS_SESSION_LABEL=ccxp-skills   # the bus's own override of the label: this case is about the bus entry, not the session registry
  run reg .claude-home "$PC" sess-c "$BATS_TEST_TMPDIR/ccxp-skills"
  unset CCXP_BUS_SESSION_LABEL
  [ "$status" -eq 0 ]; [[ "$output" != *"held by another live session"* ]]
  [ "$(agents '.home.sessions["ccxp-skills"].pid')" = "$PC" ]
}

@test "jq missing, an unsafe bus tree and a held lock each end in exit 0 within the timeout" {
  # no jq on PATH: one warning on the start hook, no config, exit 0
  B="$BATS_TEST_TMPDIR/nojq"; mkdir -p "$B"
  for t in bash env cat grep head tail sed tr cut dirname basename mkdir id date awk stat df mount ps kill sleep mktemp rm mv chmod ls sort wc od cksum uname expr find ln cp touch tee true false printf test; do
    w="$(command -v "$t" 2>/dev/null)" && [ -x "$w" ] && ln -sf "$w" "$B/$t"
  done
  run bash -c "printf '{\"session_id\":\"s\",\"cwd\":\"$BATS_TEST_TMPDIR/pointer\"}' | env PATH='$B' CCXP_VIA_CCX=1 CCXP_BUS_SESSION_PID=$PA CLAUDE_CONFIG_DIR='$P/.claude-home' '$B/bash' '$BUS' deliver --register"
  [ "$status" -eq 0 ]
  [[ "$output" == *systemMessage*jq* ]]
  [ ! -e "$(cfgf .claude-home)" ]
  # an unsafe bus folder (0755): warned, no config written, exit 0
  mkdir -p "$CCXP_BUS_ROOT"; chmod 755 "$CCXP_BUS_ROOT"
  run reg .claude-work "$PW" sw "$BATS_TEST_TMPDIR/alpha"
  [ "$status" -eq 0 ]; [[ "$(jq -r .systemMessage <<<"$output")" == *"0700"* ]]
  [ ! -e "$(cfgf .claude-work)" ]
  chmod 700 "$CCXP_BUS_ROOT"
  # a lock another process holds: the hook gives up within the 5 s hook timeout and exits 0
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  printf '%s' "$PC" > "$CCXP_BUS_ROOT/lock/agents.lock"
  start=$SECONDS
  CCXP_LOCK_WAIT_SCALE=1 run reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills"   # CI stretches lock waits by CCXP_LOCK_WAIT_SCALE; a real hook never does
  [ "$status" -eq 0 ]
  [ $((SECONDS - start)) -lt 5 ]
}

@test "registry and config hold no email, token or path outside the profile and bus tree" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  [ "$(jq -c 'keys' "$(cfgf .claude-home)")" = '["auto","name"]' ]
  [ "$(agents '[.. | strings | select(contains("/") or contains("@"))] | length')" = 0 ]
  [ "$(agents '.home.sessions.pointer | keys | map(select(. != "registered_at" and . != "session" and . != "pid" and . != "last_seen" and . != "started_at" and . != "pid_start")) | length')" = 0 ]
  ! grep -rq "@" "$(cfgf .claude-home)" "$CCXP_BUS_ROOT/agents.json"
}

@test "peers --json lists the live sessions of every profile, own marked; dead entries are not listed" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" >/dev/null
  reg .claude-work "$PW" sess-w "$BATS_TEST_TMPDIR/alpha" >/dev/null
  kill "$PB"; wait "$PB" 2>/dev/null || true
  run cli .claude-home "$PA" peers --json
  [ "$status" -eq 0 ]
  [ "$(jq -r 'map(.address) | join(",")' <<<"$output")" = home/pointer,work/alpha ]
  [ "$(jq -r 'map(select(.you) | .address) | join(",")' <<<"$output")" = home/pointer ]
  run cli .claude-home "$PA" peers
  [ "$status" -eq 0 ]
  [[ "$output" == *"home/pointer  (you)"* ]]; [[ "$output" == *"work/alpha"* ]]; [[ "$output" != *"ccxp-skills"* ]]
  run cli .claude-work "$PW" peers --json
  [ "$(jq -r 'map(select(.you) | .address) | join(",")' <<<"$output")" = work/alpha ]
}

@test "peers colours the addresses only when asked for a terminal (BUS_COLOR=always); a pipe stays plain" {
  reg .claude-home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" >/dev/null
  reg .claude-work "$PW" sess-w "$BATS_TEST_TMPDIR/alpha" >/dev/null
  unset BUS_COLOR NO_COLOR
  run cli .claude-home "$PA" peers
  [[ "$output" != *$'\033'* ]]
  BUS_COLOR=always run cli .claude-home "$PA" peers
  [[ "$output" == *$'\033[36mhome/pointer\033[0m  (you)'* ]]
  [[ "$output" == *$'\033[36mwork/alpha\033[0m'* ]]
  [ "$(printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*m//g')" = "$(cli .claude-home "$PA" peers)" ]
  BUS_COLOR=always run cli .claude-home "$PA" peers --json
  [[ "$output" != *$'\033'* ]]
}

@test "peers on an unconfigured profile exits 3" {
  run as .claude-home peers
  [ "$status" -eq 3 ]
}
