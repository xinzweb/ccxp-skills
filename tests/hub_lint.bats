#!/usr/bin/env bats
# Tests for todo/scripts/hub-lint.sh (T20261212-183657): warn-only dev/HUB.md lint.

load test_helper

SCRIPT="$REPO_ROOT/todo/scripts/hub-lint.sh"

setup() { unset GITHUB_ACTIONS; }

hub() { mkdir -p "$BATS_TEST_TMPDIR/h/dev"; cat >"$BATS_TEST_TMPDIR/h/dev/HUB.md"; }
lint() { run bash "$SCRIPT" --hub "$BATS_TEST_TMPDIR/h" "$@"; }

@test "clean file is silent about problems" {
  hub <<'MD'
## Members

- acme/alpha

## Pins

- alpha:T20261201-000001 — why
- acme/alpha:T20261202-000001
MD
  lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"structure ok"* ]]
  [[ "$output" != *"warning"* ]]
}

@test "non-member, duplicate and malformed pins warn but never fail (warn only)" {
  hub <<'MD'
## Members

- acme/alpha

## Pins

- gamma:T20261201-000001
- alpha:T20261202-000001
- alpha:T20261202-000001
- alpha:nonsense
MD
  lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"warning: pin gamma:T20261201-000001: gamma is not listed under ## Members"* ]]
  [[ "$output" == *"duplicate of an earlier pin"* ]]
  [[ "$output" == *"unrecognised pin line"* ]]
}

@test "GITHUB_ACTIONS emits ::warning annotations" {
  hub <<'MD'
## Members

- acme/alpha

## Pins

- gamma:T20261201-000001
MD
  GITHUB_ACTIONS=true lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning file=dev/HUB.md::pin gamma"* ]]
}

@test "missing HUB.md and bad usage exit 2" {
  lint
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
}
