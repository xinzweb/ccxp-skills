#!/usr/bin/env bats
# T20261211-297792: `ledger.sh reconcile --alive-from-agents` (native state from `claude agents --json`).
# Fixture only (fake ids and names, tests/fixtures/agents); never the real CLI, never the real ledger.

bats_require_minimum_version 1.5.0
load test_helper
setup() {
  FIX="$REPO_ROOT/tests/fixtures/agents/claude-agents-all-sample.json"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ccxp-ledger.json"
  L="$REPO_ROOT/hud/scripts/ledger.sh"
  unset CCXP_AGENTS_JSON_FILE
  for n in 41 42 43 45; do bash "$L" start "$n" "row $n" --task "T20260101-0000$n" >/dev/null; done
}

@test "native alone: working and blocked j<N>- jobs are alive; done and subagent rows are reported" {
  export CCXP_AGENTS_JSON_FILE="$FIX"
  run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$output" == 43$'\t'* ]]
  [[ "$output" == *$'\n'45$'\t'* ]]
  [[ "$output" != 41$'\t'* && "$output" != *$'\n'41$'\t'* && "$output" != *$'\n'42$'\t'* ]]
}

@test "native plus --alive: the dispatcher's own list keeps a row without a native session alive" {
  export CCXP_AGENTS_JSON_FILE="$FIX"
  run bash "$L" reconcile --alive 45 --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$output" == 43$'\t'* ]]
  [[ "$output" != *$'\n'45$'\t'* && "$output" != *$'\n'41$'\t'* ]]
  [ "$(printf '%s\n' "$output" | wc -l)" -eq 1 ]
}

@test "native state only adds: a native done row listed in --alive stays alive" {
  export CCXP_AGENTS_JSON_FILE="$FIX"
  run bash "$L" reconcile --alive 43 --alive-from-agents
  [[ "$output" != 43$'\t'* && "$output" == 45$'\t'* ]]
}

@test "stdin list works together with the native read" {
  export CCXP_AGENTS_JSON_FILE="$FIX"
  run bash -c 'echo 45 | bash "$0" reconcile --alive - --alive-from-agents' "$L"
  [[ "$output" == 43$'\t'* ]]
}

@test "native read missing: with --alive the output is today's, with a warning; alone exit 3, nothing printed" {
  export CCXP_AGENTS_JSON_FILE="$BATS_TEST_TMPDIR/none.json"
  run --separate-stderr bash "$L" reconcile --alive 41 --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$stderr" == *unavailable* ]]
  plain="$(bash "$L" reconcile --alive 41)"
  [ "$output" = "$plain" ]
  run --separate-stderr bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 3 ]
  [ -z "$output" ]
}

@test "native read garbage or not an array falls back like a missing read" {
  printf 'not json' > "$BATS_TEST_TMPDIR/bad.json"
  export CCXP_AGENTS_JSON_FILE="$BATS_TEST_TMPDIR/bad.json"
  run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 3 ]
  printf '{"a":1}' > "$BATS_TEST_TMPDIR/obj.json"
  CCXP_AGENTS_JSON_FILE="$BATS_TEST_TMPDIR/obj.json" run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 3 ]
}

@test "a slow or failing claude on PATH is bounded and falls back" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\nsleep 30\n' > "$BATS_TEST_TMPDIR/bin/claude"; chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH" CCXP_AGENTS_TIMEOUT=1
  start=$SECONDS
  run --separate-stderr bash "$L" reconcile --alive 41 --alive-from-agents
  [ "$status" -eq 0 ]
  [ $((SECONDS - start)) -lt 10 ]
  [[ "$output" == 42$'\t'* ]]
}

@test "a claude stub on PATH is read when no override is set" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\n[ "$1" = agents ] && cat "%s"\n' "$FIX" > "$BATS_TEST_TMPDIR/bin/claude"; chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$output" == 43$'\t'* ]]
}

@test "plain reconcile without --alive is still a usage error" {
  run bash "$L" reconcile
  [ "$status" -eq 2 ]
}

@test "a valid empty or all-done native list is a successful read, not an unavailable CLI" {
  export CCXP_AGENTS_JSON_FILE="$BATS_TEST_TMPDIR/empty.json"
  printf '[]' > "$CCXP_AGENTS_JSON_FILE"
  run --separate-stderr bash "$L" reconcile --alive 41 --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$stderr" != *unavailable* ]]
  run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  [[ "$output" == 41$'\t'* ]]
}
