#!/usr/bin/env bats
# Per-session isolation, sub-task 3 (T20261212-303878): statusline slot lookup, idle-wake next-at, rule-book stamp, line counter,
# HUD bus cache. Scratch dirs only (CLAUDE_CONFIG_DIR, CCXP_SESSIONS_DIR); never the real profile or ~/workspace/.bin.

load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_LEDGER_FILE CCXP_IDLE_DIR CCXP_RULEBOOK_FILE CCXP_HUD_CACHE_DIR
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR"
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/no-autopilot.json" CCXP_IDLE_NOW=1000000 CCXP_IDLE_WATCH=0
  S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
  IW="$REPO_ROOT/agent-pairing/scripts/idle-wake.sh"
  LC="$REPO_ROOT/agent-pairing/scripts/line-counter.sh"
  PEND="$REPO_ROOT/agent-pairing/scripts/rulebook-pending.sh"
  LIB="$REPO_ROOT/hud/scripts/hud-lib.sh"
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

ws() { printf '%s' "$BATS_TEST_TMPDIR/ws/$1"; }
reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$(ws "$3")" </dev/null; }
flag_on() { mkdir -p "$REG"; : > "$REG/.isolation"; }
two() { reg s1 "$P1" alpha; reg s2 "$P2" beta; }

@test "flag absent: idle-wake, line counter and stamp keep their legacy files, no slot folders appear" {
  two
  CCXP_SESSION=alpha run bash "$IW" plan; [ "$status" -eq 0 ]
  [ "$(cat "$CLAUDE_CONFIG_DIR/ccxp-idle/alpha/next-at")" = 1001800 ]   # the 7.7.0 per-label record, unchanged
  CCXP_SESSION=alpha run bash "$LC" reserve 2; [ "$status" -eq 0 ]
  [ -f "$CLAUDE_CONFIG_DIR/ccxp-line-counter" ]
  [ ! -d "$REG/alpha" ]
}

@test "flag on: each session keeps its own idle-wake record in <slot>/idle/next-at" {
  flag_on; two
  CCXP_SESSION=alpha run bash "$IW" plan; [ "$status" -eq 0 ]
  [ "$(cat "$REG/alpha/idle/next-at")" = 1001800 ]
  [ ! -e "$REG/beta/idle/next-at" ]
  CCXP_IDLE_NOW=1000500 CCXP_SESSION=alpha run bash "$IW" plan; [ "$status" -eq 1 ]   # alpha is pending
  CCXP_IDLE_NOW=1000500 CCXP_SESSION=beta run bash "$IW" plan; [ "$status" -eq 0 ]    # beta is not
  [ "$(cat "$REG/beta/idle/next-at")" = 1002300 ]
  [ ! -e "$CLAUDE_CONFIG_DIR/ccxp-idle/alpha/next-at" ]
}

@test "flag on: line numbers run per session in <slot>/line-counter" {
  flag_on; two
  CCXP_SESSION=alpha run bash "$LC" reserve 3; [ "$status" -eq 0 ]
  CCXP_SESSION=beta run bash "$LC" reserve 1; [ "$output" = '`  1`' ]
  [ "$(CCXP_SESSION=alpha bash "$LC" peek)" = 4 ]
  [ "$(CCXP_SESSION=beta bash "$LC" peek)" = 2 ]
  [ ! -e "$CLAUDE_CONFIG_DIR/ccxp-line-counter" ]
}

@test "flag on: the rule-book surfaced stamp is per slot, the marker stays profile-wide" {
  flag_on; two
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  export CCXP_DECISIONS_FILE="$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
  bash "$PEND" mark
  MARK="${CCXP_DECISIONS_FILE%.json}.rulebook-pending"; [ -f "$MARK" ]
  CCXP_SESSION=alpha run bash "$PEND" surface; [[ "$output" == *"Rule book export pending"* ]]
  CCXP_SESSION=alpha run bash "$PEND" surface; [ -z "$output" ]                        # once per marker in alpha
  CCXP_SESSION=beta run bash "$PEND" surface; [[ "$output" == *"Rule book export pending"* ]]   # beta still hears it
  [ -f "$REG/alpha/rulebook-stamp" ]; [ -f "$REG/beta/rulebook-stamp" ]
  bash "$PEND" clear
  [ ! -e "$MARK" ]; [ ! -e "$REG/alpha/rulebook-stamp" ]
}

# --- statusline ---

ledger_with() { # <slot> <job title>
  mkdir -p "$REG/$1"
  jq -n --arg t "$2" '{schema: 5, next_job: 2, running: [{job: 1, title: $t, flags: ""}], parked: [], threads: []}' > "$REG/$1/ledger.json"
}

@test "statusline: flag on, each session id shows only its own slot ledger (no spawn of session.sh)" {
  flag_on; two; ledger_with alpha "alpha job"; ledger_with beta "beta job"
  run bash -c "source '$LIB'; sl-ledger-json null s1 | jq -r '[.running[].title] | join(\",\")'"
  [ "$output" = "alpha job" ]
  run bash -c "source '$LIB'; sl-ledger-json null s2 | jq -r '[.running[].title] | join(\",\")'"
  [ "$output" = "beta job" ]
}

@test "statusline: an alias (id after /clear) still finds the slot" {
  flag_on; two; ledger_with alpha "alpha job"
  jq '.aliases = ["s1-old"]' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  run bash -c "source '$LIB'; sl-ledger-json null s1-old | jq -r '.running[0].title'"
  [ "$output" = "alpha job" ]
}

@test "statusline: unresolved or unknown session fails toward an empty ledger, never another session's rows" {
  flag_on; two; ledger_with alpha "alpha job"
  run bash -c "source '$LIB'; sl-ledger-json null nobody"; [ -z "$output" ]
  run bash -c "source '$LIB'; sl-ledger-json null ''"; [ -z "$output" ]
  run bash -c "source '$LIB'; sl-ledger-file nobody"; [ "$output" = "$REG/.none/ledger.json" ]
}

@test "statusline: flag on shows no other-sessions registry chip" {
  flag_on; two
  run bash -c "source '$LIB'; sl-session-json s1"; [ -z "$output" ]
}

@test "statusline: flag absent is the legacy ledger and the registry chip logic is untouched" {
  two
  run bash -c "source '$LIB'; sl-ledger-file s1"; [ "$output" = "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
  run bash -c "source '$LIB'; sl-session-json s1 | jq -r .others"; [ "$output" = 1 ]
}

@test "statusline: CCXP_LEDGER_FILE still wins" {
  flag_on; two
  CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/x.json" run bash -c "source '$LIB'; sl-ledger-file s1"
  [ "$output" = "$BATS_TEST_TMPDIR/x.json" ]
}

@test "hud-data --json carries the slot's ledger for the stdin session_id" {
  flag_on; two; ledger_with alpha "alpha job"; ledger_with beta "beta job"
  r=$(mkdir -p "$BATS_TEST_TMPDIR/r" && git init -q "$BATS_TEST_TMPDIR/r" && echo "$BATS_TEST_TMPDIR/r")
  run bash -c "printf '{\"cwd\":\"%s\",\"session_id\":\"s2\"}' '$r' | bash '$REPO_ROOT/hud/scripts/hud-data.sh' --json | jq -r '[.ledger.running[].title] | join(\",\")'"
  [ "$output" = "beta job" ]
}

@test "hud bus cache: flag on, a fresh cache file in the slot is the one read (per slot, not shared)" {
  flag_on; two
  printf '%s\n%s\n' "$(date +%s)" '{"who":"alpha"}' > "$REG/alpha/hud-bus-info"
  run bash -c "source '$LIB'; source '$REPO_ROOT/hud/scripts/hud-bus.sh'; hud-bus-info '$REPO_ROOT' s1"
  [ "$output" = '{"who":"alpha"}' ]
  run bash -c "source '$LIB'; source '$REPO_ROOT/hud/scripts/hud-bus.sh'; hud-bus-info '$REPO_ROOT' s2"
  [ "$output" != '{"who":"alpha"}' ]
}

@test "flag on: the stamp is recorded even when the slot folder does not exist yet" {
  flag_on; reg s1 "$P1" alpha; rm -rf "$REG/alpha"
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md" CCXP_DECISIONS_FILE="$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
  bash "$PEND" mark
  CCXP_SESSION=alpha run bash "$PEND" surface; [[ "$output" == *"Rule book export pending"* ]]
  CCXP_SESSION=alpha run bash "$PEND" surface; [ -z "$output" ]
}
