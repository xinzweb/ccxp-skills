#!/usr/bin/env bats
# Spike T20261207-406741: which job-row fields can come from `claude agents --json`.
# Uses a hand-made sanitized fixture (fake ids and names) and a fake `claude`;
# never calls the real CLI. No behavior of ledger.sh is changed by this test.

load test_helper
setup() {
  FIX="$REPO_ROOT/tests/fixtures/agents/claude-agents-all-sample.json"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ccxp-ledger.json"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\n[ "$1" = agents ] && cat "%s"\n' "$FIX" > "$BATS_TEST_TMPDIR/bin/claude"
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  L="$REPO_ROOT/hud/scripts/ledger.sh"
  for n in 41 42 43 45; do
    printf "x\n" > "$BATS_TEST_TMPDIR/c$n.md"
    bash "$L" start "$n" "row $n" --context "$BATS_TEST_TMPDIR/c$n.md" --task "T20260101-0000$n" >/dev/null
  done
}

# Native read: job number from the j<N>- name, plus native state and id.
native-rows() {
  claude agents --json --all | jq -r '.[] | select((.name // "") | test("^j[0-9]+-"))
    | [(.name | capture("^j(?<n>[0-9]+)-").n), .state, (.waitingFor // "-"), .id] | @tsv'
}

@test "native rows give state, waitingFor and id for ccxp-named jobs only" {
  run native-rows
  [ "$status" -eq 0 ]
  [[ "$output" == *$'41\tworking\t-\taaaa1111'* ]]
  [[ "$output" == *$'42\tblocked\tinput needed\tbbbb2222'* ]]
  [[ "$output" == *$'44\tfailed\t-\tdddd4444'* ]]
  [[ "$output" != *scratch* && "$output" != *dispatcher* ]]
}

@test "alive list derived from native state drives the existing reconcile" {
  alive="$(native-rows | awk -F'\t' '$2=="working"||$2=="blocked"{print $1}' | paste -sd, -)"
  [ "$alive" = "41,42" ]
  run bash "$L" reconcile --alive "$alive"
  [ "$status" -eq 0 ]
  # r43 (done natively) and r45 (no native session: a subagent job) are reported as not alive
  [[ "$output" == 43$'\t'* ]]
  [[ "$output" == *$'\n'45$'\t'* ]]
  [[ "$output" != 41$'\t'* && "$output" != *$'\n'41$'\t'* ]]
}

@test "fields native lacks stay in the ledger row" {
  run jq -r '.running[] | select(.job==41) | [.task, .context] | @tsv' "$CCXP_LEDGER_FILE"
  [[ "$output" == T20260101-000041$'\t'* ]]
  run jq -e '[.[] | keys[]] | map(select(. == "task" or . == "thread" or . == "question" or . == "context")) | length == 0' "$FIX"
  [ "$status" -eq 0 ]
}
