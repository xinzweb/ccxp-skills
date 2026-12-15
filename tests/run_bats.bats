#!/usr/bin/env bats
# .github/scripts/run-bats.sh job-count computation (T20261016-393753)

load test_helper

setup() {
  source "$BATS_TEST_DIRNAME/../.github/scripts/run-bats.sh"
  unset BATS_JOBS BATS_JOBS_FORCE CI BATS_CPUS BATS_RAM_MB BATS_JOB_MB
}

@test "local: half the cpus when RAM is plentiful" {
  BATS_CPUS=4 BATS_RAM_MB=65536 run bats-jobs
  [ "$output" = 2 ]
}

@test "local: low RAM clamps jobs" {
  BATS_CPUS=16 BATS_RAM_MB=1600 run bats-jobs
  [ "$output" = 2 ]
}

@test "local: hard cap applies" {
  BATS_CPUS=64 BATS_RAM_MB=262144 run bats-jobs
  [ "$output" = 4 ]
}

@test "local: floor of 1" {
  BATS_CPUS=1 BATS_RAM_MB=256 run bats-jobs
  [ "$output" = 1 ]
}

@test "CI=true defaults to 4" {
  CI=true BATS_CPUS=2 BATS_RAM_MB=1024 run bats-jobs
  [ "$output" = 4 ]
}

@test "BATS_JOBS override is clamped, BATS_JOBS_FORCE lifts the clamp" {
  BATS_JOBS=2 run bats-jobs; [ "$output" = 2 ]
  BATS_JOBS=12 run bats-jobs; [ "$output" = 4 ]
  BATS_JOBS=12 BATS_JOBS_FORCE=1 run bats-jobs; [ "$output" = 12 ]
}

@test "invalid BATS_JOBS is rejected" {
  BATS_JOBS=abc run bats-jobs
  [ "$status" = 2 ]
}
