#!/usr/bin/env bats
# tests/lock.bats — _session/lock.sh wait budget (T20261120-160823).

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  L="$BATS_TEST_TMPDIR/x.lock"
  source "$REPO_ROOT/_session/lock.sh"
  unset CCXP_LOCK_WAIT_SCALE   # CI exports one (run-bats.sh); these tests pick their own
}

old_lock() { lock_try "$L"; touch -t "$(date -v-10S +%Y%m%d%H%M.%S 2>/dev/null || date -d '-10 seconds' +%Y%m%d%H%M.%S)" "$L"; }

@test "lock_acquire waits until its wall-clock deadline, not for a count of fast iterations" {
  lock_try "$L"
  s=$(date +%s)
  run lock_acquire "$L" 60 2 0.1      # budget rounds up to 1 s
  e=$(date +%s)
  [ "$status" -eq 1 ]
  [ $(( e - s )) -ge 1 ]
}

@test "lock_acquire gets a lock released while it waits" {
  lock_try "$L"
  ( sleep 1; rm -f "$L" ) &
  run lock_acquire "$L" 60 50 0.1     # 5 s budget
  [ "$status" -eq 0 ]
  wait
}

@test "CCXP_LOCK_WAIT_SCALE stretches the deadline" {
  lock_try "$L"
  ( sleep 5; rm -f "$L" ) &
  CCXP_LOCK_WAIT_SCALE=1 run lock_acquire "$L" 60 10 0.1   # 1 s budget: gives up first
  [ "$status" -eq 1 ]
  CCXP_LOCK_WAIT_SCALE=8 run lock_acquire "$L" 60 10 0.1   # 8 s budget: gets it
  [ "$status" -eq 0 ]
  wait
}

@test "CCXP_LOCK_WAIT_SCALE also scales the stale age (a slow live holder is not broken)" {
  old_lock
  CCXP_LOCK_WAIT_SCALE=1 run lock_acquire "$L" 5 1 0.1     # 10 s old > 5 s: broken, taken
  [ "$status" -eq 0 ]
  rm -f "$L"; old_lock
  CCXP_LOCK_WAIT_SCALE=4 run lock_acquire "$L" 5 1 0.1     # stale age 20 s: not broken, times out
  [ "$status" -eq 1 ]
}

@test "a bad CCXP_LOCK_WAIT_SCALE falls back to 1" {
  lock_try "$L"
  CCXP_LOCK_WAIT_SCALE=abc run lock_acquire "$L" 60 1 0.1
  [ "$status" -eq 1 ]
}
