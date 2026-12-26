#!/usr/bin/env bats
# Trial only (T20261226-408699): a deliberate race, a fixed wait that is barely longer than the program's.
load test_helper

@test "trial: the file is there after a fixed wait (racy on purpose)" {
  bash -c 'sleep 0.2; : > "$1"' _ "$BATS_TEST_TMPDIR/done" 3>&- &
  sleep 0.23
  [ -f "$BATS_TEST_TMPDIR/done" ]
}
