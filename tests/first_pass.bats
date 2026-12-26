#!/usr/bin/env bats
# first-pass.py: a script and the local model before Claude reads (T20261226-121247). The lane is a stub.

load test_helper

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_HUD_CACHE_DIR="$T/cache" CCXP_LEDGER_FILE="$T/ledger.json" TMPDIR="$T/tmp"
  export CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_SCORECARD_DIR="$T/cards"
  unset CCXP_FIRSTPASS
  mkdir -p "$T/tmp" "$T/bin"
  FIRST="$REPO_ROOT/agent-pairing/scripts/first-pass.py"
  LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
  echo "# brief" >"$T/context.md"
  cat >"$T/harness.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("first_pass", sys.argv[1])
module = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(module)
sys.exit(module.main(sys.argv[3:], launcher=[sys.argv[2]]))
PY
  cat >"$T/bin/lane" <<'STUB'
#!/bin/bash
d="${0%/*}"
printf '%s\n' "$*" >"$d/args"; cat >"$d/question"
[ -f "$d/refuse" ] && { echo "r7 failed reason=memory"; exit 9; }
echo "r7 done result=$d/answer.json seconds=2.0 tokens=900 tool_calls=0"
STUB
  chmod +x "$T/bin/lane"
  # a long test output with one failure in the middle
  cat >"$T/suite.sh" <<'SH'
for i in $(seq 1 100); do echo "ok $i fine"; done
echo "not ok 101 the parser keeps the last field"
echo "# expected 4 fields, got 3"
for i in $(seq 102 200); do echo "ok $i fine"; done
echo "ok 201 a FAILED upload is reported"
exit 1
SH
}

with_stub() { run python3 "$T/harness.py" "$FIRST" "$T/bin/lane" "$@"; }
start_line() { run bash "$LEDGER" start 1 "a job" --context "$T/context.md" "$@"; }

@test "a job's brief holds the part with the lane set up, not without it or with the switch off" {
  start_line
  [ "$status" -eq 0 ]
  [ -z "$output" ]                                        # no lane
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  start_line
  [[ "$output" == *"Local first pass"* && "$output" == *"first-pass.py run"* && "$output" == *"scout.py run"* ]]
  [[ "$output" == *"--kind picture"* && "$output" == *"Never through the local model"* ]]
  CCXP_FIRSTPASS=0 run bash "$LEDGER" start 1 "a job" --context "$T/context.md"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  echo '{"firstpass": false}' >"$CCXP_LOCAL_CONFIG"
  start_line
  [ -z "$output" ]
  echo '{"picture": false}' >"$CCXP_LOCAL_CONFIG"
  start_line
  [[ "$output" == *"first-pass.py run"* && "$output" != *"--kind picture"* ]]
}

@test "the dispatcher's start line and the --task repeat print no part" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  start_line --agent general-purpose/sonnet
  [[ "$output" != *"Local first pass"* ]]
  start_line --task T20261226-121247
  [[ "$output" != *"Local first pass"* ]]
}

@test "the autopilot dispatch prompt ends with the part where the lane is set up" {
  run bash "$REPO_ROOT/autopilot/scripts/autopilot-state.sh" dispatch-prompt "$T/clone"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Local first pass"* ]]
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  run bash "$REPO_ROOT/autopilot/scripts/autopilot-state.sh" dispatch-prompt "$T/clone"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Local first pass"* ]]
}

@test "run keeps the whole output, shows the failing lines and keeps the exit code" {
  run python3 "$FIRST" run -- bash "$T/suite.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exit: 1"* && "$output" == *"101: not ok 101 the parser keeps the last field"* ]]
  [[ "$output" == *"102: # expected 4 fields, got 3"* && "$output" != *"ok 50 fine"* ]]
  file=$(sed -n 's/^output goes to: //p' <<<"$output")
  [ "$(wc -l <"$file")" -eq 202 ]
  [[ "$output" != *"picked 3"* && "$output" == *"picked 2 lines:"* ]]
  [ ! -e "$T/state/jobs" ]                                # no --ask: the model is not asked
}

@test "--ask: each answer carries a line found in the output; an invented quote is dropped" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  echo '[{"answer":"the parser test fails","quote":"not ok 101 the parser keeps the last field"},
         {"answer":"the disk is full","quote":"write error: no space left"}]' >"$T/bin/answer.json"
  with_stub run --ask "what failed?" -- bash "$T/suite.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"line 101: the parser test fails"* && "$output" != *"the disk is full"* ]]
  [[ "$output" == *"1 answer(s) dropped"* ]]
  grep -q -- "--kind batch --card-kind firstpass" "$T/bin/args"
  grep -q "what failed?" "$T/bin/question"
}

@test "--ask fails open to the file when the lane gives nothing" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  touch "$T/bin/refuse"
  with_stub run --ask "what failed?" -- bash "$T/suite.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"model: none (memory): read the file"* && "$output" == *"full: "* ]]
  CCXP_FIRSTPASS=0 with_stub run --ask "what failed?" -- bash "$T/suite.sh"
  [[ "$output" == *"model: none (off: CCXP_FIRSTPASS=0)"* ]]
}

@test "a short output is printed as it is and the model is not asked" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  with_stub run --ask "what?" -- echo "one line"
  [ "$status" -eq 0 ]
  [[ "$output" == *"  one line"* ]]
  [ ! -e "$T/bin/args" ]
}

@test "a credential stays out of the model and is masked in what is printed" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  key="ghp_$(printf 'a%.0s' $(seq 1 36))"
  printf 'for i in $(seq 1 60); do echo ok; done\necho "error: bad key %s"\n' "$key" >"$T/leak.sh"
  with_stub run --ask "what?" -- bash "$T/leak.sh"
  [[ "$output" == *"[masked]"* && "$output" != *"$key"* && "$output" == *"credential-shaped"* ]]
  [ ! -e "$T/bin/args" ]
}

@test "what a guard or the publish rule refuses does not run behind the wrapper" {
  OUTSIDE="/srv/ccxp-nothing-here-$$"   # outside every temp folder, also where the test's HOME is under /tmp
  run python3 "$FIRST" run -- rm -rf "$OUTSIDE"
  [ "$status" -eq 125 ]
  [[ "$output" == *"refused, nothing ran"* ]]
  run python3 "$FIRST" run -- bash -c "git push origin main; touch $T/ran"
  [ "$status" -eq 125 ]
  [ ! -e "$T/ran" ]
  run python3 "$FIRST" run -- printenv
  [ "$status" -eq 125 ]
  printf 'x\n' >"$T/.env"
  run python3 "$FIRST" file "$T/.env"
  [ "$status" -eq 125 ]
  # typed in front of the wrapper, an override must not reach the guards; a merge through the API is a merge
  CCXP_ALLOW_RM=1 CCXP_ALLOW_ENV_DUMP=1 run python3 "$FIRST" run -- rm -rf "$OUTSIDE"
  [ "$status" -eq 125 ]
  CCXP_ALLOW_SECRETS=1 CCXP_ALLOW_ENV_DUMP=1 run python3 "$FIRST" run -- printenv
  [ "$status" -eq 125 ]
  run python3 "$FIRST" run -- gh api -X PUT repos/o/r/pulls/1/merge
  [ "$status" -eq 125 ]
  run python3 "$FIRST" run -- gh api graphql -f query="mutation {
    mergePullRequest(input: {}) { clientMutationId } }"
  [ "$status" -eq 125 ]
  PATH=/bin run "$(command -v python3)" "$FIRST" run -- /bin/rm -rf "$OUTSIDE"
  [ "$status" -eq 125 ]
  run python3 "$FIRST" run -- git log --oneline -1 --merges
  [ "$status" -ne 125 ]
}
