#!/usr/bin/env bats
# _session/session.sh slot, ledger-file, isolation (T20261212-235218). Scratch dirs only; never the real profile.

load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_LEDGER_FILE
  S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID; spawn_sleeper 300; P3=$SPAWNED_PID
}

teardown() { kill "$P1" "$P2" "$P3" 2>/dev/null || true; }

ws() { printf '%s' "$BATS_TEST_TMPDIR/ws/$1"; }
reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$(ws "$3")" </dev/null; }
flag_on() { mkdir -p "$REG"; : > "$REG/.isolation"; }

@test "record carries slot equal to the label" {
  reg s1 "$P1" alpha
  [ "$(jq -r .slot "$REG/s1.json")" = alpha ]
}

@test "flag absent: no slot folder, ledger-file is the legacy path, isolation status is off" {
  reg s1 "$P1" alpha
  [ ! -d "$REG/alpha" ]
  run bash "$S" ledger-file --session s1
  [ "$status" -eq 0 ]; [ "$output" = "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
  run bash "$S" isolation status
  [ "$status" -eq 1 ]
}

@test "flag on: register creates a mode-700 slot folder named like the label, restart reuses it" {
  flag_on
  reg s1 "$P1" alpha
  [ -d "$REG/alpha" ]
  m="$(stat -c %a "$REG/alpha" 2>/dev/null || stat -f %Lp "$REG/alpha")"; [ "$m" = 700 ]
  echo keep > "$REG/alpha/ledger.json"
  kill "$P1"; wait "$P1" 2>/dev/null || true
  reg s9 "$P2" alpha
  [ "$(jq -r .label "$REG/s9.json")" = alpha ]
  [ "$(cat "$REG/alpha/ledger.json")" = keep ]
  run bash "$S" isolation status
  [ "$status" -eq 0 ]
}

@test "two live sessions on one repo get separate slots (named anchors)" {
  flag_on
  reg s1 "$P1" alpha; CCXP_ANCHOR=alpha-two reg s2 "$P2" alpha
  [ -d "$REG/alpha" ]; [ -d "$REG/alpha-two" ]
  run bash "$S" ledger-file --session s1; [ "$output" = "$REG/alpha/ledger.json" ]
  run bash "$S" ledger-file --session s2; [ "$output" = "$REG/alpha-two/ledger.json" ]
}

@test "slot resolves by CCXP_SESSION (label, id) and by session id; CCXP_LEDGER_FILE wins" {
  flag_on
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run env CCXP_SESSION=beta bash "$S" slot; [ "$output" = "$REG/beta" ]
  run env CCXP_SESSION=s1 bash "$S" slot; [ "$output" = "$REG/alpha" ]
  run bash "$S" slot --session s2; [ "$output" = "$REG/beta" ]
  run env CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/x/ledger.json" CCXP_SESSION=beta bash "$S" ledger-file
  [ "$output" = "$BATS_TEST_TMPDIR/x/ledger.json" ]
  run env CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/x/ledger.json" bash "$S" slot
  [ "$output" = "$BATS_TEST_TMPDIR/x" ]
}

@test "hook JSON session_id resolves the slot (--hook)" {
  flag_on
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run bash -c "echo '{\"session_id\":\"s2\",\"cwd\":\"/tmp\"}' | bash '$S' ledger-file --hook"
  [ "$output" = "$REG/beta/ledger.json" ]
}

@test "fail-safe: flag on, unresolvable caller, slots present: exit 3 naming live labels, never the legacy file" {
  flag_on
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run bash "$S" ledger-file --session nobody --cwd /tmp
  [ "$status" -eq 3 ]
  [[ "$output" == *alpha* && "$output" == *beta* ]]
  [[ "$output" != *ccxp-ledger.json* ]]
}

@test "fail-safe: --fail-open prints a never-created empty path under .none" {
  flag_on
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run bash "$S" ledger-file --session nobody --cwd /tmp --fail-open
  [ "$status" -eq 0 ]; [ "$output" = "$REG/.none/ledger.json" ]
  [ ! -e "$REG/.none" ]
}

@test "flag on, no slot folder at all: unresolvable caller gets the legacy file" {
  flag_on
  run bash "$S" ledger-file --session nobody --cwd /tmp
  [ "$status" -eq 0 ]; [ "$output" = "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
}

@test "flag on: ledger-file creates a missing slot folder for a resolved session registered before the flag" {
  reg s1 "$P1" alpha
  [ ! -d "$REG/alpha" ]
  flag_on
  run bash "$S" ledger-file --session s1
  [ "$status" -eq 0 ]; [ "$output" = "$REG/alpha/ledger.json" ]; [ -d "$REG/alpha" ]
}

@test "labels are never a path escape: unsafe label gives a safe folder name" {
  flag_on
  mkdir -p "$BATS_TEST_TMPDIR/ws/we ird" "$BATS_TEST_TMPDIR/ws/we_ird" "$BATS_TEST_TMPDIR/ws/.hid"
  reg s1 "$P1" "we ird"
  [ -d "$REG/we-ird" ]
  [ "$(jq -r .slot "$REG/s1.json")" = we-ird ]
  # a second live name that normalizes to the same key is refused the anchor and gets its own unanchored slot
  reg s2 "$P2" "we_ird" >/dev/null
  [ "$(jq -r .slot "$REG/s2.json")" != we-ird ]
  [ -d "$REG/$(jq -r .slot "$REG/s2.json")" ]
  # a leading dot is stripped, never a hidden or parent folder
  reg s3 "$P3" ".hid"
  [ "$(jq -r .slot "$REG/s3.json")" = hid ]
  [ ! -e "$REG/.hid" ]
}

@test "slot and ledger-file never write outside the scratch profile (CCXP_SESSIONS_DIR override)" {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/alt"
  mkdir -p "$CCXP_SESSIONS_DIR"; : > "$CCXP_SESSIONS_DIR/.isolation"
  reg s1 "$P1" alpha
  [ -d "$CCXP_SESSIONS_DIR/alpha" ]; [ ! -d "$REG" ]
}
