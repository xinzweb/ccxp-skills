#!/usr/bin/env bats
# Trial only (T20261226-408699): a deliberate race between two timers 2 ms apart.
load test_helper

@test "trial: the shorter wait finishes first (racy on purpose)" {
  local out="$BATS_TEST_TMPDIR/order"
  ( sleep 0.200; echo first >> "$out" ) 3>&- &
  ( sleep 0.202; echo second >> "$out" ) 3>&- &
  wait
  [ "$(head -1 "$out")" = first ]
}
