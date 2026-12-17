#!/usr/bin/env bats
# Tests for _session/clone-lock.sh — the host-local per-clone agent lock (T20261019-187676).

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  export LOCK_STATE_DIR="$BATS_TEST_TMPDIR/locks"
  export LOCK_BOOT_ID="boot1"
  export LOCK_SELF_SESSION="sess-aaaa"
  source "$REPO_ROOT/_session/clone-lock.sh"
  KEY=0123456789abcdef
  sleep 300 3>&- >/dev/null 2>&1 & HOLDER_A=$!
  sleep 300 3>&- >/dev/null 2>&1 & HOLDER_B=$!
  export LOCK_SELF_PID="$HOLDER_A"
}

teardown() {
  kill "$HOLDER_A" "$HOLDER_B" 2>/dev/null || true
  [ -z "${EXTRA_PID:-}" ] || kill "$EXTRA_PID" 2>/dev/null || true
}

@test "sourcing is side-effect free" {
  [ ! -e "$LOCK_STATE_DIR" ]
}

@test "clone_lock_key_of: current shape yields the path-hash, others fail" {
  run clone_lock_key_of cc1-0a1b2c3d:0123456789abcdef
  [ "$status" -eq 0 ]; [ "$output" = 0123456789abcdef ]
  run clone_lock_key_of Alex
  [ "$status" -eq 1 ]
  run clone_lock_key_of deadbeef@buildhost
  [ "$status" -eq 1 ]
  run clone_lock_key_of "host:/some/path"
  [ "$status" -eq 1 ]
}

@test "clone_lock_state is none without a lock" {
  run clone_lock_state "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = none ]
}

@test "clone_lock_acquire creates the lock, then re-enters as mine" {
  run clone_lock_acquire "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = acquired ]
  run clone_lock_state "$KEY"; [ "$output" = mine ]
  run clone_lock_acquire "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = mine ]
}

@test "clone_lock_acquire refuses a live holder (rc 3) and names pid and session" {
  clone_lock_acquire "$KEY" >/dev/null
  LOCK_SELF_PID="$HOLDER_B" LOCK_SELF_SESSION=sess-bbbb run clone_lock_acquire "$KEY"
  [ "$status" -eq 3 ]
  [ "$output" = "held:$HOLDER_A:sess-aaaa" ]
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"; [ "$output" = held ]
}

@test "clone_lock_release removes my lock, refuses another's" {
  clone_lock_acquire "$KEY" >/dev/null
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_release "$KEY"
  [ "$status" -eq 3 ]; [ "$output" = not-mine ]
  run clone_lock_release "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = released ]
  run clone_lock_state "$KEY"; [ "$output" = none ]
}

@test "a dead holder is taken over" {
  clone_lock_acquire "$KEY" >/dev/null
  kill "$HOLDER_A"; wait "$HOLDER_A" 2>/dev/null || true
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"
  [ "$output" = stale:dead ]
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_acquire "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = took-over:dead ]
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"; [ "$output" = mine ]
}

@test "PID reuse: same pid with a different start time reads stale:dead" {
  clone_lock_acquire "$KEY" >/dev/null
  sed -i.bak 's/^pid_start=.*/pid_start=Mon Jan  1 00:00:00 1990/' "$LOCK_STATE_DIR/$KEY/holder"
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"
  [ "$output" = stale:dead ]
}

@test "a changed boot id reads stale:rebooted when the holder is not provably the same process" {
  clone_lock_acquire "$KEY" >/dev/null
  sed -i.bak 's/^pid_start=.*/pid_start=Mon Jan  1 00:00:00 1990/' "$LOCK_STATE_DIR/$KEY/holder"
  LOCK_BOOT_ID=boot2 LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"
  [ "$output" = stale:rebooted ]
  LOCK_BOOT_ID=boot2 LOCK_SELF_PID="$HOLDER_B" run clone_lock_acquire "$KEY"
  [ "$output" = took-over:rebooted ]
}

@test "a changed boot id does not break a live holder with the same start time (clock step)" {
  clone_lock_acquire "$KEY" >/dev/null
  LOCK_BOOT_ID=boot2 LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"
  [ "$output" = held ]
}

@test "an unknown boot id never counts as changed" {
  clone_lock_acquire "$KEY" >/dev/null
  LOCK_BOOT_ID="" LOCK_SELF_PID="$HOLDER_B" run clone_lock_state "$KEY"
  [ "$output" = held ]
}

@test "two racing acquirers: exactly one wins" {
  local out1="$BATS_TEST_TMPDIR/r1" out2="$BATS_TEST_TMPDIR/r2"
  ( LOCK_SELF_PID="$HOLDER_A" clone_lock_acquire "$KEY" >"$out1" 2>&1; echo "rc=$?" >>"$out1" ) 3>&- &
  local w1=$!
  ( LOCK_SELF_PID="$HOLDER_B" clone_lock_acquire "$KEY" >"$out2" 2>&1; echo "rc=$?" >>"$out2" ) 3>&- &
  local w2=$!
  wait "$w1" || true
  wait "$w2" || true
  local wins; wins=$(grep -l 'rc=0' "$out1" "$out2" | wc -l | tr -d ' ')
  [ "$wins" -eq 1 ]
}

@test "two racing takers of a stale lock: exactly one wins" {
  clone_lock_acquire "$KEY" >/dev/null
  kill "$HOLDER_A"; wait "$HOLDER_A" 2>/dev/null || true
  sleep 300 3>&- >/dev/null 2>&1 & EXTRA_PID=$!
  local out1="$BATS_TEST_TMPDIR/t1" out2="$BATS_TEST_TMPDIR/t2"
  ( LOCK_SELF_PID="$HOLDER_B" clone_lock_acquire "$KEY" >"$out1" 2>&1; echo "rc=$?" >>"$out1" ) 3>&- &
  local w1=$!
  ( LOCK_SELF_PID="$EXTRA_PID" clone_lock_acquire "$KEY" >"$out2" 2>&1; echo "rc=$?" >>"$out2" ) 3>&- &
  local w2=$!
  wait "$w1" || true
  wait "$w2" || true
  local wins; wins=$(grep -l 'rc=0' "$out1" "$out2" | wc -l | tr -d ' ')
  [ "$wins" -eq 1 ]
}

@test "a lock dir with no holder file: held within 10 s, stale:incomplete after" {
  mkdir -p "$LOCK_STATE_DIR/$KEY"
  run clone_lock_state "$KEY"; [ "$output" = held ]
  LOCK_NOW=$(( $(date +%s) + 60 )) run clone_lock_state "$KEY"
  [ "$output" = stale:incomplete ]
  LOCK_NOW=$(( $(date +%s) + 60 )) run clone_lock_acquire "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = took-over:dead ]
}

@test "clone_lock_is_stale mirrors clone_lock_state" {
  run clone_lock_is_stale "$KEY"; [ "$status" -ne 0 ]
  clone_lock_acquire "$KEY" >/dev/null
  run clone_lock_is_stale "$KEY"; [ "$status" -ne 0 ]
  kill "$HOLDER_A"; wait "$HOLDER_A" 2>/dev/null || true
  LOCK_BOOT_ID=boot2 LOCK_SELF_PID="$HOLDER_B" run clone_lock_is_stale "$KEY"; [ "$status" -eq 0 ]
}

@test "clone_lock_force_unlock prints the holder and removes the lock" {
  clone_lock_acquire "$KEY" >/dev/null
  LOCK_SELF_PID="$HOLDER_B" run clone_lock_force_unlock "$KEY"
  [ "$status" -eq 0 ]
  [[ "$output" == *"pid=$HOLDER_A"* ]]
  [[ "$output" == *unlocked ]]
  run clone_lock_state "$KEY"; [ "$output" = none ]
}

@test "clone_lock_gc removes leftover .stale-* directories only" {
  mkdir -p "$LOCK_STATE_DIR/.stale-$KEY-1" "$LOCK_STATE_DIR/$KEY"
  run clone_lock_gc; [ "$status" -eq 0 ]
  [ ! -e "$LOCK_STATE_DIR/.stale-$KEY-1" ]
  [ -d "$LOCK_STATE_DIR/$KEY" ]
}

@test "a subagent reusing the parent pid and session is mine" {
  clone_lock_acquire "$KEY" >/dev/null
  run bash -c 'source "$1"; clone_lock_acquire "$2"' _ "$REPO_ROOT/_session/clone-lock.sh" "$KEY"
  [ "$status" -eq 0 ]; [ "$output" = mine ]
}

@test "no resolvable identity: acquire fails closed with rc 2" {
  unset LOCK_SELF_PID CLAUDE_PID
  CCXP_SESSION_PID="" PATH="$PATH" LOCK_NO_ANCESTOR=1 run clone_lock_acquire "$KEY"
  [ "$status" -eq 2 ]
}

@test "clone_lock_holder prints the holder file or fails" {
  run clone_lock_holder "$KEY"; [ "$status" -eq 1 ]
  clone_lock_acquire "$KEY" >/dev/null
  run clone_lock_holder "$KEY"; [ "$status" -eq 0 ]
  [[ "$output" == *"v=1"* ]]
  [[ "$output" == *"session_id=sess-aaaa"* ]]
}
