#!/usr/bin/env bats
# Spike T20261207-321460: dry-run mapping of routines to native scheduled tasks.
# Temp dirs only; the script prints text and creates nothing.

load test_helper
setup() {
  export CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_ROUTINES_PROFILE_FILE="$BATS_TEST_TMPDIR/none.yml"
  export CCXP_RITUAL_BASE="$BATS_TEST_TMPDIR/base"
  S="$REPO_ROOT/agent-pairing/scripts/routine-native-plan.sh"
}

@test "plan prints one line per built-in routine and says it is a dry run" {
  cd "$BATS_TEST_TMPDIR"
  run bash "$S"
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "DRY RUN:"* ]]
  [[ "$output" == *"standup: cron '00 09 * * 1,2,3,4,5,6,0'"* ]]
  [[ "$output" == *"ipm: cron '00 09 * * 1,2,3,4,5'"* ]]
  [[ "$output" == *"retro: cron '00 09 * * 5,6,0'"* ]]
}

@test "gaps are named: week catch-up, companion claim, repo scope" {
  cd "$BATS_TEST_TMPDIR"
  run bash "$S"
  [ "$status" -eq 0 ]
  [[ "$output" == *"catch-up days"* ]]
  [[ "$output" == *"also_claims retro"* ]]
  [[ "$output" == *"fresh clone"* ]]
}

@test "an every: routine maps to /loop or desktop, with the cloud 1-hour floor noted" {
  mkdir -p "$BATS_TEST_TMPDIR/r/dev/TODO"
  git -C "$BATS_TEST_TMPDIR/r" init -q
  printf 'routines:\n  poll:\n    description: d\n    schedule: {days: daily, every: 15m}\n    steps:\n      - {skill: "/todo"}\n' > "$BATS_TEST_TMPDIR/r/dev/.routines.yml"
  run bash "$S" --repo "$BATS_TEST_TMPDIR/r"
  [ "$status" -eq 0 ]
  [[ "$output" == *"poll: every 900s"*"cloud minimum is 1 hour"* ]]
}

@test "the script creates no file and no schedule" {
  cd "$BATS_TEST_TMPDIR"
  before="$(find "$BATS_TEST_TMPDIR" | sort)"
  run bash "$S"
  [ "$status" -eq 0 ]
  [ "$before" = "$(find "$BATS_TEST_TMPDIR" | sort)" ]
}

@test "an every: routine of two hours may use cloud" {
  mkdir -p "$BATS_TEST_TMPDIR/r/dev/TODO"
  git -C "$BATS_TEST_TMPDIR/r" init -q
  printf 'routines:\n  slow:\n    description: d\n    schedule: {days: daily, every: 2h}\n    steps:\n      - {skill: "/todo"}\n' > "$BATS_TEST_TMPDIR/r/dev/.routines.yml"
  run bash "$S" --repo "$BATS_TEST_TMPDIR/r"
  [ "$status" -eq 0 ]
  [[ "$output" == *"slow: every 7200s -> cloud or desktop cron"* ]]
}

@test "an explicit at: time is used as hour and minute" {
  mkdir -p "$BATS_TEST_TMPDIR/r/dev/TODO"
  git -C "$BATS_TEST_TMPDIR/r" init -q
  printf 'routines:\n  t:\n    description: d\n    schedule: {days: daily, at: "14:30", once_per: day}\n    steps:\n      - {skill: "/todo"}\n' > "$BATS_TEST_TMPDIR/r/dev/.routines.yml"
  run bash "$S" --repo "$BATS_TEST_TMPDIR/r"
  [[ "$output" == *"t: cron '30 14 * * 1,2,3,4,5,6,0'"* ]]
}
