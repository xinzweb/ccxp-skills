#!/usr/bin/env bats
# _bus/bus.sh leave (T20261219-254902): the SessionEnd hook drops this session's bus registration at once on a clean exit.
# Temp bus root, fake profiles, sleep processes as fake claude pids; never the owner's real profile or ~/.ccxp.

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
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work" "$P/prof-none" "$BATS_TEST_TMPDIR/repo-alpha" "$BATS_TEST_TMPDIR/repo-zeta"
  export NOW=2026-12-19T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR CCXP_VIA_CCX
  as home init --name home >/dev/null
  as work init --name work >/dev/null
  spawn_sleeper 300; PA=$SPAWNED_PID
  spawn_sleeper 300; PB=$SPAWNED_PID
  spawn_sleeper 300; PW=$SPAWNED_PID
}

teardown() { local p; for p in "${PA:-}" "${PB:-}" "${PW:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
hook() {
  local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit"}' "$sid" "$cwd" \
    | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"
}
# end <profile> <pid> <session id> <reason>: the SessionEnd hook of that session
end() {
  local a="$1" pid="$2" sid="$3" reason="$4"
  printf '{"session_id":"%s","hook_event_name":"SessionEnd","reason":"%s"}' "$sid" "$reason" \
    | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" leave
}
cli() { local a="$1" pid="$2"; shift 2; CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
isolate() { mkdir -p "$P/prof-$1/ccxp-sessions"; : > "$P/prof-$1/ccxp-sessions/.isolation"; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
agents() { jq -r "$1" "$CCXP_BUS_ROOT/agents.json"; }

start_sessions() {
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver --register >/dev/null
  sleep 1.1
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
}

@test "a clean exit removes only this session's entry; other sessions and profiles are untouched" {
  start_sessions
  run end home "$PA" sess-a prompt_input_exit
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha ]
  [ "$(agents '.work.sessions | keys | join(",")')" = "$(basename "$BATS_TEST_TMPDIR")" ]
  run cli home "$PB" peers
  [[ "$output" == *"home/repo-alpha"* ]]; [[ "$output" != *"repo-zeta"* ]]
}

@test "the primary passes to the next oldest live session" {
  start_sessions
  end home "$PA" sess-a logout
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver >/dev/null
  # the bare profile mailbox is now read by repo-alpha: a note to "home" is delivered to it
  as work send --to home "for the primary" >/dev/null
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$(ctx <<<"$output")" == *"> for the primary"* ]]
}

@test "an unread mailbox survives: the label is known but dead, a send queues with the not-live warning, a restart gets the notes" {
  isolate home
  start_sessions
  cli home "$PB" send --to home/repo-zeta "wait for me" >/dev/null
  run end home "$PA" sess-a other
  [ "$status" -eq 0 ]
  [ "$(agents '.home.sessions["repo-zeta"].pid_start')" = left ]
  run cli home "$PB" peers
  [[ "$output" != *"repo-zeta"* ]]
  run cli home "$PB" send --to home/repo-zeta "second"
  [ "$status" -eq 0 ]; [[ "$output" == *"queued"* ]]; [[ "$output" == *"not live, queued"* ]]
  kill "$PA"; wait "$PA" 2>/dev/null || true # the session's process exits after its SessionEnd hook
  spawn_sleeper 300; PC=$SPAWNED_PID
  run hook home "$PC" sess-a2 "$BATS_TEST_TMPDIR/repo-zeta" deliver --register
  kill "$PC" 2>/dev/null
  [[ "$(ctx <<<"$output")" == *"> wait for me"* ]]; [[ "$(ctx <<<"$output")" == *"> second"* ]]
}

@test "a read mailbox is dropped with the entry: the label is then unknown" {
  start_sessions
  end home "$PA" sess-a other
  run cli home "$PB" send --to home/repo-zeta "gone"
  [ "$status" -eq 3 ]; [[ "$output" == *"unknown recipient"* ]]
}

@test "clear and resume do not unregister a session that keeps running" {
  start_sessions
  end home "$PA" sess-a clear
  end home "$PA" sess-a resume
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha,repo-zeta ]
  [ "$(agents '.home.sessions["repo-zeta"].pid_start')" != left ]
}

@test "after /clear the session id differs: the same process is still matched by pid and start time" {
  start_sessions
  end home "$PA" sess-after-clear logout
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha ]
}

@test "a session id that is not registered, from another process, removes nothing" {
  start_sessions
  run end home "$PW" sess-unknown logout
  [ "$status" -eq 0 ]
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha,repo-zeta ]
}

@test "the session's own watcher stops; another session's watcher keeps running" {
  start_sessions
  mkdir -p "$CCXP_BUS_ROOT/watch"
  ( exec -a "bash $BUS watch" sleep 300 ) & WA=$!
  ( exec -a "bash $BUS watch" sleep 300 ) & WB=$!
  printf '%s' "$WA" > "$CCXP_BUS_ROOT/watch/home.repo-zeta.pid"
  printf '%s' "$WB" > "$CCXP_BUS_ROOT/watch/home.repo-alpha.pid"
  end home "$PA" sess-a other
  sleep 0.3
  ! kill -0 "$WA" 2>/dev/null
  kill -0 "$WB" 2>/dev/null
  kill "$WB" 2>/dev/null
  [ ! -e "$CCXP_BUS_ROOT/watch/home.repo-zeta.pid" ]
}

@test "no bus config: a silent no-op that creates nothing" {
  run end none "$PA" sess-a other
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$P/prof-none/ccxp-bus" ]
}

@test "a second call is idempotent and silent" {
  start_sessions
  end home "$PA" sess-a other
  run end home "$PA" sess-a other
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha ]
}

@test "hooks.json wires SessionEnd to bus.sh leave with a short timeout" {
  run jq -r '.hooks.SessionEnd[0].hooks[0] | "\(.command) \(.timeout)"' "$REPO_ROOT/hooks/hooks.json"
  [[ "$output" == *"_bus/bus.sh"*" leave 5" ]]
}
