#!/usr/bin/env bats
# The bus SessionStart hook sets the session title to the bus address (T20261219-217570). Temp bus root, fake profile folders, sleep
# processes as fake claude pids; never the owner's real profile or ~/.ccxp.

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
  mkdir -p "$HOME" "$P/.claude-home" "$P/.claude-work" "$BATS_TEST_TMPDIR/pointer"
  export NOW=2026-12-14T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR CCXP_LEDGER_FILE CCXP_VIA_CCX CCXP_BUS_AUTO CCXP_BUS_TITLE
  spawn_sleeper 300; PA=$SPAWNED_PID
  spawn_sleeper 300; PB=$SPAWNED_PID
}

teardown() { local p; for p in "${PA:-}" "${PB:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

# start <profile folder> <pid> <session id> <json extras> [env...]: the register hook (ccx session unless VIA=0) with extra input fields
start() {
  local a="$1" pid="$2" sid="$3" extra="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"SessionStart"%s}' "$sid" "$BATS_TEST_TMPDIR/pointer" "$extra" \
    | env "CCXP_VIA_CCX=${VIA-1}" "$@" CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/$a" bash "$BUS" deliver --register
}

@test "startup on a registered session emits the bus address as sessionTitle" {
  run start .claude-home "$PA" sess-a ',"source":"startup"'
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput | [.hookEventName, .sessionTitle] | join("|")' <<<"$output")" = 'SessionStart|home/pointer' ]
  [ "$(jq -r 'keys | join(",")' <<<"$output")" = hookSpecificOutput ]
}

@test "resume and fork set the title too" {
  run start .claude-home "$PA" sess-a ',"source":"resume"'
  [ "$(jq -r '.hookSpecificOutput.sessionTitle' <<<"$output")" = home/pointer ]
  run start .claude-home "$PA" sess-a ',"source":"fork"'
  [ "$(jq -r '.hookSpecificOutput.sessionTitle' <<<"$output")" = home/pointer ]
}

@test "other sources (clear, compact) and a missing source set no title" {
  run start .claude-home "$PA" sess-a ',"source":"clear"'
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run start .claude-home "$PA" sess-a ',"source":"compact"'
  [ -z "$output" ]
  run start .claude-home "$PA" sess-a ''
  [ -z "$output" ]
}

@test "a custom session_title in the input is never overwritten" {
  run start .claude-home "$PA" sess-a ',"source":"resume","session_title":"my own name"'
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "CCXP_BUS_TITLE=0 opts out" {
  run start .claude-home "$PA" sess-a ',"source":"startup"' CCXP_BUS_TITLE=0
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "a session that is not on the bus gets no title" {
  VIA=0
  run start .claude-home "$PA" sess-a ',"source":"startup"'
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "a title next to unread notes stays one valid JSON object with the context" {
  run start .claude-home "$PA" sess-a ',"source":"startup"'
  [ "$status" -eq 0 ]
  run start .claude-work "$PB" sess-b ',"source":"startup"'
  [ "$status" -eq 0 ]
  run env CCXP_VIA_CCX=1 CCXP_BUS_SESSION_PID="$PB" CLAUDE_CONFIG_DIR="$P/.claude-work" bash "$BUS" send --to home/pointer "hello title"
  [ "$status" -eq 0 ]
  run start .claude-home "$PA" sess-a ',"source":"resume"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 1 ]
  jq -e . <<<"$output" >/dev/null
  [ "$(jq -r '.hookSpecificOutput.sessionTitle' <<<"$output")" = home/pointer ]
  [[ "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$output")" == *"hello title"* ]]
  [ -n "$(jq -r '.systemMessage' <<<"$output")" ]
}
