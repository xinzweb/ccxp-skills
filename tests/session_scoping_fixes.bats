#!/usr/bin/env bats
# T20261211-336874: small scoping fixes for a profile with several live sessions (idle wake, rule-book stamp,
# alerts duty owner, persona and terms locks). Temp profile and state paths only; the real profile is never read or written.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME" "$BATS_TEST_TMPDIR/ws"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_ALERTS CCXP_IDLE_WAKE CCXP_IDLE_MINUTES
  export CCXP_ALERTS_DIR="$BATS_TEST_TMPDIR/alerts" CCXP_CONTEXT_DIR="$BATS_TEST_TMPDIR/ctx" CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  export CCXP_IDLE_DIR="$BATS_TEST_TMPDIR/idle" AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/no-autopilot.json"
  export CCXP_IDLE_NOW=1000000 CCXP_ALERTS_NOW=1794247200 CCXP_IDLE_WATCH=0
  S="$REPO_ROOT/_session/session.sh"
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$BATS_TEST_TMPDIR/ws/$3" </dev/null; }
two_sessions() {
  reg s1 "$P1" alpha
  sleep 1.1   # started_at has one-second resolution; s1 must be the older one
  reg s2 "$P2" beta
}
as() { CCXP_SESSION="$1" "${@:2}"; }

# --- alerts duty owner ------------------------------------------------------------------------------------------

@test "alerts: two live sessions, only the oldest passes check; the other prints nothing and leaves the rate limit alone" {
  two_sessions
  run as s2 bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check
  [ "$status" -eq 1 ]; [ -z "$output" ]
  [ ! -e "$CCXP_ALERTS_DIR/last-check" ]
  run as s1 bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check
  [ "$status" -eq 0 ]; [ "$output" = "-" ]
  [ -e "$CCXP_ALERTS_DIR/last-check" ]
}

@test "alerts: exactly one owner among the live sessions, and it moves to the next oldest when the owner dies" {
  two_sessions
  n=0
  for s in s1 s2; do
    CCXP_SESSION=$s bash "$S" is-primary && n=$((n + 1)) || true
  done
  [ "$n" -eq 1 ]
  kill "$P1"; wait "$P1" 2>/dev/null || true
  CCXP_SESSION=s2 run bash "$S" is-primary; [ "$status" -eq 0 ]
  CCXP_SESSION=s2 run bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check; [ "$status" -eq 0 ]
}

@test "alerts: one live session, no registry, or an unresolved caller behave as before (the check runs)" {
  run bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check
  [ "$status" -eq 0 ]; [ "$output" = "-" ]
  rm -rf "$CCXP_ALERTS_DIR"
  reg s1 "$P1" alpha
  CCXP_SESSION=s1 run bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check
  [ "$status" -eq 0 ]
  rm -rf "$CCXP_ALERTS_DIR"
  reg s2 "$P2" beta
  CCXP_SESSION=nobody run bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check   # unresolved: never zero owners
  [ "$status" -eq 0 ]
}

# --- idle wake ----------------------------------------------------------------------------------------------------

@test "idle wake: each registered session keeps its own next-at file and arms its own wake" {
  two_sessions
  CCXP_SESSION=s1 run bash "$REPO_ROOT/agent-pairing/scripts/idle-wake.sh" plan
  [ "$status" -eq 0 ]; [ "$output" = "schedule 1800" ]
  CCXP_SESSION=s2 run bash "$REPO_ROOT/agent-pairing/scripts/idle-wake.sh" plan
  [ "$status" -eq 0 ]; [ "$output" = "schedule 1800" ]
  [ "$(cat "$CCXP_IDLE_DIR/alpha/next-at")" = 1001800 ]
  [ "$(cat "$CCXP_IDLE_DIR/beta/next-at")" = 1001800 ]
  [ ! -e "$CCXP_IDLE_DIR/next-at" ]
  CCXP_SESSION=s1 run bash "$REPO_ROOT/agent-pairing/scripts/idle-wake.sh" plan   # its own wake is pending
  [ "$status" -eq 1 ]
  CCXP_SESSION=s2 run bash "$REPO_ROOT/agent-pairing/scripts/idle-wake.sh" status
  [[ "$output" == *"next=1001800" ]]
}

@test "idle wake: an unregistered session keeps the profile-wide next-at" {
  run bash "$REPO_ROOT/agent-pairing/scripts/idle-wake.sh" plan
  [ "$output" = "schedule 1800" ]; [ "$(cat "$CCXP_IDLE_DIR/next-at")" = 1001800 ]
}

# --- rule-book surfaced stamp -------------------------------------------------------------------------------------

@test "rule book: one session's surfaced stamp does not hide the pending note from another session" {
  two_sessions
  export CCXP_DECISIONS_FILE="$CLAUDE_CONFIG_DIR/ccxp-decisions.json" CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/book.md"
  P="$REPO_ROOT/agent-pairing/scripts/rulebook-pending.sh"
  bash "$P" mark
  CCXP_SESSION=s1 run bash "$P" surface; [ -n "$output" ]
  CCXP_SESSION=s1 run bash "$P" surface; [ -z "$output" ]   # once per marker change, per session
  CCXP_SESSION=s2 run bash "$P" surface; [ -n "$output" ]   # the other session still sees it
  CCXP_SESSION=s2 run bash "$P" surface; [ -z "$output" ]
  bash "$P" clear
  [ -z "$(ls "$CLAUDE_CONFIG_DIR" | grep surfaced || true)" ]
}

@test "rule book: an unregistered session keeps the single profile-wide stamp" {
  export CCXP_DECISIONS_FILE="$CLAUDE_CONFIG_DIR/ccxp-decisions.json" CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/book.md"
  P="$REPO_ROOT/agent-pairing/scripts/rulebook-pending.sh"
  bash "$P" mark
  run bash "$P" surface; [ -n "$output" ]
  [ -e "$CLAUDE_CONFIG_DIR/ccxp-decisions.rulebook-pending.surfaced" ]
}

# --- terms lock ---------------------------------------------------------------------------------------------------

@test "terms: concurrent adds from several sessions lose nothing" {
  export CCXP_WTF_FILE="$BATS_TEST_TMPDIR/profile/wtf.json"
  cd "$BATS_TEST_TMPDIR"
  pids=()
  for i in 1 2 3 4 5 6 7 8; do
    bash "$REPO_ROOT/agent-pairing/scripts/terms.sh" add "t$i" "meaning $i" >/dev/null 2>&1 &
    pids+=($!)
  done
  for p in "${pids[@]}"; do wait "$p"; done
  [ "$(jq '.terms | length' "$CCXP_WTF_FILE")" -eq 8 ]
  [ ! -e "$CCXP_WTF_FILE.lock" ]
}

@test "terms: a stale lock is broken and the write goes ahead" {
  export CCXP_WTF_FILE="$BATS_TEST_TMPDIR/profile/wtf.json"
  mkdir -p "$(dirname "$CCXP_WTF_FILE")"; echo 99999 >"$CCXP_WTF_FILE.lock"; touch -t 202001010000 "$CCXP_WTF_FILE.lock"
  cd "$BATS_TEST_TMPDIR"
  run bash "$REPO_ROOT/agent-pairing/scripts/terms.sh" add zz "last word"
  [ "$status" -eq 0 ]; [ "$output" = "noted: zz = last word" ]
}

# --- persona refresh lock -----------------------------------------------------------------------------------------

@test "persona refresh: two sessions starting together refresh once (one .bak, one message)" {
  PLUG="$BATS_TEST_TMPDIR/plugin"; PR="$BATS_TEST_TMPDIR/pprofile"
  mkdir -p "$PLUG/hooks" "$PLUG/_session" "$PLUG/_files" "$PLUG/agent-pairing/assets" "$PLUG/agent-pairing/scripts" "$PR/agents"
  cp "$REPO_ROOT/_files/keep-copy.sh" "$PLUG/_files/"
  cp "$REPO_ROOT/hooks/persona-check.sh" "$PLUG/hooks/"
  cp "$REPO_ROOT/_session/profile-dir.sh" "$REPO_ROOT/_session/lock.sh" "$PLUG/_session/"
  cp "$REPO_ROOT/agent-pairing/scripts/agent-pairing.sh" "$PLUG/agent-pairing/scripts/"
  echo "persona v2" >"$PLUG/agent-pairing/assets/ccxp-agent.md"; echo "persona v1" >"$PR/agents/ccxp-agent.md"
  echo '{"agent":"ccxp-agent"}' >"$PR/settings.json"
  out1="$BATS_TEST_TMPDIR/o1"; out2="$BATS_TEST_TMPDIR/o2"
  (CLAUDE_CONFIG_DIR="$PR" bash "$PLUG/hooks/persona-check.sh" </dev/null >"$out1" 2>&1) &
  a=$!
  (CLAUDE_CONFIG_DIR="$PR" bash "$PLUG/hooks/persona-check.sh" </dev/null >"$out2" 2>&1) &
  b=$!
  wait "$a"; wait "$b"
  [ "$(cat "$PR/agents/ccxp-agent.md")" = "persona v2" ]
  [ "$(ls "$PR/agents" | grep -c '^ccxp-agent.md.bak-' || true)" -eq 1 ]
  [ "$(cat "$out1" "$out2" | grep -c refreshed || true)" -eq 1 ]
  [ ! -e "$PR/ccxp-persona-check.lock" ]
}
