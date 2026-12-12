#!/usr/bin/env bats
# _bus/bus.sh addresses under per-session isolation (T20261212-831210; design T20261212-144625 section 7):
# address <profile>/<label>, no bare-profile address, unknown label rejected with nothing written, known but dead label queued
# with a warning. Scratch bus root and fake profiles only; never the owner's real profile or ~/.ccxp.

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
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work" "$BATS_TEST_TMPDIR/repo-alpha" "$BATS_TEST_TMPDIR/repo-zeta"
  export NOW=2026-11-23T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR CCXP_LEDGER_FILE
  as home init --name home >/dev/null
  as work init --name work >/dev/null
  sleep 300 >/dev/null 2>&1 3>&- &  PA=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
}

teardown() { local p; for p in "${PA:-}" "${PB:-}" "${PW:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
hook() {
  local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit"}' "$sid" "$cwd" \
    | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"
}
cli() { local a="$1" pid="$2"; shift 2; CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
isolate() { mkdir -p "$P/prof-$1/ccxp-sessions"; : > "$P/prof-$1/ccxp-sessions/.isolation"; }

start_sessions() {
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver --register >/dev/null
  sleep 1.1
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
}

@test "flag on: a bare profile name is an error that lists the live addresses, nothing written" {
  isolate work
  start_sessions
  before="$(cat "$CCXP_BUS_ROOT"/inbox/home.jsonl | wc -c)"
  run cli work "$PW" send --to home "hello"
  [ "$status" -eq 3 ]
  [[ "$output" == *"not an address"* ]]
  [[ "$output" == *"home/repo-alpha"* ]]; [[ "$output" == *"home/repo-zeta"* ]]
  [ "$(cat "$CCXP_BUS_ROOT"/inbox/home.jsonl | wc -c)" -eq "$before" ]
  [ ! -s "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl" ]; [ ! -s "$CCXP_BUS_ROOT/inbox/home.repo-zeta.jsonl" ]
}

@test "flag on: <profile>/<label> of a live session is delivered to that session only" {
  isolate work
  start_sessions
  run cli work "$PW" send --to home/repo-alpha "for alpha"
  [ "$status" -eq 0 ]
  [[ "$output" == queued* ]]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [ -z "$output" ]
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$(ctx <<<"$output")" == *"> for alpha"* ]]
}

@test "flag on: an unknown label is rejected, nothing is written, the live addresses are listed" {
  isolate work
  start_sessions
  run cli work "$PW" send --to home/nosuch "x"
  [ "$status" -eq 3 ]
  [[ "$output" == *"nothing written"* ]]; [[ "$output" == *"home/repo-alpha"* ]]
  [ ! -e "$CCXP_BUS_ROOT/inbox/home.nosuch.jsonl" ]
  run cli work "$PW" send --to nobody/x "x"
  [ "$status" -eq 3 ]
  [ ! -e "$CCXP_BUS_ROOT/inbox/nobody.x.jsonl" ]
}

@test "flag on: a known but dead label is queued with a warning and delivered when the label registers again" {
  isolate work
  start_sessions
  kill "$PB"; wait "$PB" 2>/dev/null || true
  run cli work "$PW" send --to home/repo-alpha "while you were away"
  [ "$status" -eq 0 ]
  [[ "$output" == *"queued"* ]]; [[ "$output" == *"not live, queued"* ]]
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  run hook home "$PB" sess-b2 "$BATS_TEST_TMPDIR/repo-alpha" deliver --register
  [[ "$(ctx <<<"$output")" == *"> while you were away"* ]]
}

@test "flag on: a live label gets no warning" {
  isolate work
  start_sessions
  run cli work "$PW" send --to home/repo-zeta "hi"
  [ "$status" -eq 0 ]
  [[ "$output" != *"not live"* ]]
}

@test "flag on: two live sessions of one repo keep unique names (-2)" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-alpha" deliver --register >/dev/null
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver --register >/dev/null
  [ "$(jq -r '.home.sessions | keys | join(",")' "$CCXP_BUS_ROOT/agents.json")" = repo-alpha,repo-alpha-2 ]
}

@test "flag absent: the bare name still goes to the oldest live session and a dead label queues silently (byte-identical)" {
  start_sessions
  run cli work "$PW" send --to home "to primary"
  [ "$status" -eq 0 ]; [[ "$output" == queued* ]]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [[ "$(ctx <<<"$output")" == *"> to primary"* ]]
  kill "$PB"; wait "$PB" 2>/dev/null || true
  run cli work "$PW" send --to home/repo-alpha "dead one"
  [ "$status" -eq 0 ]; [[ "$output" != *"not live"* ]]
  run cli work "$PW" send --to home/nosuch "x"
  [ "$status" -eq 3 ]; [[ "$output" == *"registered:"* ]]
}

@test "flag on: a profile with no session records still takes the bare name (old receiver)" {
  isolate work
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  CCXP_BUS_NAME=legacy as home init --name legacy >/dev/null 2>&1 || true
  jq '.oldbox = {label: "oldbox", last_seen: "2026-11-23T11:00:00Z", pid: 1, session: "s"}' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && cat "$BATS_TEST_TMPDIR/a.json" > "$CCXP_BUS_ROOT/agents.json"
  run cli work "$PW" send --to oldbox "legacy receiver"
  [ "$status" -eq 0 ]; [[ "$output" == queued* ]]
}
