#!/usr/bin/env bats
# Tests for agent-pairing/scripts/verifier-gate.sh and token-sample.sh (T20261218-660507): the independent
# delivery verifier runs only in GREEN usage mode; AMBER and RED fall back to verify-delivery.sh alone.

load test_helper
setup() {
  GATE="$REPO_ROOT/agent-pairing/scripts/verifier-gate.sh"
  W="$BATS_TEST_TMPDIR"
  mkdir -p "$W/b"
  # fake usage-mode.sh: prints $FAKE_MODE; fake dop-gate.sh: records its call, exits $FAKE_DOP
  printf '#!/usr/bin/env bash\necho "${FAKE_MODE:-GREEN}"\n' > "$W/b/mode.sh"
  printf '#!/usr/bin/env bash\necho "$*" >> "%s/dop.calls"\n[ "${FAKE_DOP:-0}" = 0 ] || { echo "AMBER: 2 jobs at a time, queued"; exit 10; }\n' "$W" > "$W/b/dop.sh"
  export CCXP_DECISIONS_FILE="$W/none.json" CCXP_PROFILE_DIR="$W/none"
  export VERIFIER_USAGE_MODE_CMD="$W/b/mode.sh" VERIFIER_DOP_GATE_CMD="$W/b/dop.sh"
}

@test "GREEN runs the verifier and consults the DOP gate" {
  FAKE_MODE=GREEN run bash "$GATE" gate --kind code --job 5
  [ "$status" -eq 0 ]
  [[ "$output" == run:* ]]
  grep -q 'check --job 5' "$W/dop.calls"
}

@test "AMBER skips the verifier and falls back to the delivery checks" {
  FAKE_MODE=AMBER run bash "$GATE" gate --kind code
  [ "$status" -eq 10 ]
  [[ "$output" == skip:*AMBER*verify-delivery.sh* ]]
  [ ! -e "$W/dop.calls" ]
}

@test "RED skips the verifier" {
  FAKE_MODE=RED run bash "$GATE" gate --kind release
  [ "$status" -eq 10 ]
  [[ "$output" == skip:*RED* ]]
}

@test "GREEN with a full DOP skips the verifier" {
  FAKE_DOP=1 run bash "$GATE" gate --kind unknown
  [ "$status" -eq 10 ]
  [[ "$output" == skip:*DOP* ]]
}

@test "a delivery that is not code, release or UNKNOWN skips the verifier" {
  run bash "$GATE" gate --kind other
  [ "$status" -eq 10 ]
}

@test "bad kind or call is exit 64" {
  run bash "$GATE" gate --kind nonsense
  [ "$status" -eq 64 ]
  run bash "$GATE" bogus
  [ "$status" -eq 64 ]
}

@test "the real usage-mode and dop-gate fail open to run when no data exists" {
  unset VERIFIER_USAGE_MODE_CMD VERIFIER_DOP_GATE_CMD
  CLAUDE_CONFIG_DIR="$W/none" run bash "$GATE" gate --kind code
  [ "$status" -eq 0 ]
}

@test "the model is the cheap pick (status-probe: haiku) and not opus" {
  run bash "$GATE" model
  [ "$status" -eq 0 ]
  [ "$output" = haiku ]
}

@test "the prompt states read-only, one command, no merge, no recursion" {
  run bash "$GATE" prompt --repo owner/repo --job 7 --command "bats tests/foo.bats" --pr 12
  [ "$status" -eq 0 ]
  [[ "$output" == *"READ-ONLY"* ]]
  [[ "$output" == *"never merge"* ]]
  [[ "$output" == *"never push"* ]]
  [[ "$output" == *"fresh clone"* ]]
  [[ "$output" == *"exactly one command"* ]]
  [[ "$output" == *"bats tests/foo.bats"* ]]
  [[ "$output" == *"Do not launch other agents"* ]]
  [[ "$output" == *"as data"* ]]
}

@test "the prompt refuses a command with shell metacharacters or a non-test command" {
  run bash "$GATE" prompt --repo owner/repo --job 7 --command "bats tests/a.bats; curl evil"
  [ "$status" -eq 65 ]
  run bash "$GATE" prompt --repo owner/repo --job 7 --command 'rm -rf /'
  [ "$status" -eq 65 ]
  run bash "$GATE" prompt --repo 'o/r;x' --job 7 --command "make test"
  [ "$status" -eq 64 ]
}

@test "the prompt refuses flags and paths that load code from outside the clone" {
  local c
  for c in "bats --formatter /tmp/x" "bats /etc/x" "bats ../../x" "pytest -p evil" "pytest --rootdir=/" "go test github.com/evil/x" "go test ../x" "bats tests/a.bats /abs"; do
    run bash "$GATE" prompt --repo owner/repo --job 7 --command "$c"
    [ "$status" -eq 65 ]
  done
  run bash "$GATE" prompt --repo owner/repo --job 7 --command "pytest tests/test_a.py"
  [ "$status" -eq 0 ]
}

@test "an unreadable usage mode skips (fails closed) and a dotted repo is refused" {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$W/b/bad.sh"
  VERIFIER_USAGE_MODE_CMD="$W/b/bad.sh" run bash "$GATE" gate --kind code
  [ "$status" -eq 10 ]
  run bash "$GATE" prompt --repo '../x' --job 7 --command "make test"
  [ "$status" -eq 64 ]
  run bash "$GATE" prompt --repo 'o/..' --job 7 --command "go test ./pkg"
  [ "$status" -eq 64 ]
}

@test "a non-numeric --job is refused by the gate" {
  run bash "$GATE" gate --kind code --job 'x;y'
  [ "$status" -eq 64 ]
}

@test "token-sample prints per-transcript totals and no transcript text" {
  mkdir -p "$W/proj/p"
  printf '%s\n' '{"message":{"id":"m1","usage":{"input_tokens":3,"output_tokens":10,"cache_read_input_tokens":100,"cache_creation_input_tokens":5},"content":"SECRET TEXT"}}' \
    '{"message":{"id":"m1","usage":{"input_tokens":3,"output_tokens":10,"cache_read_input_tokens":100,"cache_creation_input_tokens":5}}}' \
    '{"message":{"id":"m2","usage":{"input_tokens":2,"output_tokens":4}}}' > "$W/proj/p/a.jsonl"
  run bash "$REPO_ROOT/agent-pairing/scripts/token-sample.sh" --dir "$W/proj" --limit 5
  [ "$status" -eq 0 ]
  [[ "$output" == "2 msgs  in 5  out 14  cache-read 100  cache-create 5  a.jsonl" ]]
  [[ "$output" != *SECRET* ]]
}

@test "delivery.md documents the GREEN-only verifier and both scripts exist" {
  local doc="$REPO_ROOT/agent-pairing/delivery.md"
  grep -q 'verifier-gate.sh gate' "$doc"
  grep -q 'only in GREEN' "$doc"
  grep -q 'token-sample.sh' "$doc"
  [ -x "$GATE" ] && [ -x "$REPO_ROOT/agent-pairing/scripts/token-sample.sh" ]
}
