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
more=""; [ -f "$d/rejected.json" ] && more=" files=1 pieces=1 partial rejected=$d/rejected.json"
echo "r7 done result=$d/answer.json seconds=2.0 tokens=900 tool_calls=0$more"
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

@test "--ask: what the lane set aside is counted as dropped, and only 1 in 10 keeps the card good" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  echo '[{"answer":"the parser test fails","quote":"not ok 101 the parser keeps the last field"}]' >"$T/bin/answer.json"
  echo '[{"answer":"the disk is full","quote":"write error: no space left"}]' >"$T/bin/rejected.json"
  with_stub run --ask "what failed?" -- bash "$T/suite.sh"
  [[ "$output" == *"line 101: the parser test fails"* && "$output" == *"1 answer(s) dropped"* ]]
  run grep -l '"good"' "$CCXP_SCORECARD_DIR"/*.json
  [ "$status" -ne 0 ]
  jq -nc '[range(10) | {answer: "n\(.)", quote: "not ok 101 the parser keeps the last field"}]' >"$T/bin/answer.json"
  with_stub run --ask "what failed?" -- bash "$T/suite.sh"
  [[ "$output" == *"1 answer(s) dropped"* ]]
  grep -q '"good"' "$CCXP_SCORECARD_DIR"/*.json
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

# A log as `gh run view --log-failed` prints it: job, step, timestamp, then the line, with colours.
ci_log() {
  local i
  stamp() { printf 'suite (shard 1/4)\tUNKNOWN STEP\t2026-01-02T03:04:%02d.1234567Z %s\n' "$((i % 60))" "$1"; }
  printf 'suite (shard 1/4)\tUNKNOWN STEP\t\xef\xbb\xbf2026-01-02T03:04:00.1234567Z Current runner version\n'
  # the runner echoes the script it runs; gh writes its colour codes as the characters ^ and [
  i=2; stamp '^[[36;1m# run the suite; a FAILED shard says error: here^[[0m'
  i=3; stamp $'\x1b(B\x1b[mok 3 fine'
  for i in $(seq 4 60); do stamp "ok $i fine"; done
  i=61; stamp "ok 61 a FAILED upload is reported"
  i=62; stamp '^[[31mnot ok 62 a moved folder ends the watcher^[[0m'
  i=63; stamp "# (in test file tests/watch.bats, line 213)"
  for i in $(seq 64 120); do stamp "ok $i fine"; done
}

@test "a GitHub Actions log: prefix and colours do not hide the failing test, the numbers stay the file's" {
  ci_log >"$T/ci.log"
  run python3 "$FIRST" file "$T/ci.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"picked 2 lines:"* && "$output" == *"62: not ok 62 a moved folder ends the watcher"* ]]
  [[ "$output" == *"63: # (in test file tests/watch.bats, line 213)"* && "$output" == *"120: ok 120 fine"* ]]
  [[ "$output" != *"UNKNOWN STEP"* && "$output" != *$'\x1b'* && "$output" != *"a FAILED upload"* ]]
  # the raw download has the timestamp alone
  cut -f3- "$T/ci.log" >"$T/raw.log"
  run python3 "$FIRST" file "$T/raw.log"
  [[ "$output" == *"picked 2 lines:"* && "$output" == *"62: not ok 62 a moved folder"* ]]
}

@test "a credential behind a written colour code is masked" {
  key="ghp_$(printf 'a%.0s' $(seq 1 36))"
  { ci_log; printf 's\tx\t2026-01-02T03:05:00.1234567Z error: bad key ^[[32m%s^[[0m\n' "$key"; } >"$T/ci.log"
  run python3 "$FIRST" file "$T/ci.log"
  [[ "$output" == *"error: bad key [masked]"* && "$output" != *"$key"* ]]
}

@test "--ask on a CI log: the model reads the bare lines and its quote is found at the file's line" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  ci_log >"$T/ci.log"
  echo '[{"answer":"the watcher test fails","quote":"not ok 62 a moved folder ends the watcher"}]' >"$T/bin/answer.json"
  with_stub file "$T/ci.log" --ask "what failed?"
  [[ "$output" == *"line 62: the watcher test fails"* && "$output" != *"dropped"* ]]
  run grep -l "UNKNOWN STEP" "$T"/tmp/first-pass-*/excerpt.txt
  [ "$status" -eq 1 ]
}

@test "bats pretty output: redrawn and coloured lines are read as the terminal shows them" {
  {
    for i in $(seq 1 60); do
      printf '\x1b[0m\x1b[1G   a wrong key FAILED %s\x1b[K\x1b[77G%s/61\x1b[2G\x1b[1G \xe2\x9c\x93 a wrong key FAILED %s\x1b[K\r\n' "$i" "$i" "$i"
    done
    printf '\x1b[0m\x1b[1G   the parser\x1b[K\x1b[77G61/61\x1b[2G\x1b[31;1m\x1b[1G \xe2\x9c\x97 the parser keeps the last field\x1b[K\r\n'
    printf '\x1b[0m\x1b[31;22m   expected 4 fields, got 3\x1b[0m\r\n'
  } >"$T/pretty.log"
  run python3 "$FIRST" file "$T/pretty.log"
  [[ "$output" == *"picked 1 lines:"* && "$output" == *"61:  ✗ the parser keeps the last field"* ]]
  [[ "$output" == *"62:    expected 4 fields, got 3"* && "$output" != *$'\x1b'* && "$output" != *$'\r'* ]]
}

@test "a failing exit or a CI log with no picked line says so plainly" {
  run python3 "$FIRST" run -- bash -c 'for i in $(seq 1 60); do echo "step $i"; done; exit 3'
  [[ "$output" == *"picked no line"*"does not mean nothing failed"* ]]
  run python3 "$FIRST" run -- bash -c 'for i in $(seq 1 60); do echo "step $i"; done'
  [[ "$output" != *"picked no line"* ]]
  ci_log | grep -v -e 'not ok' -e 'Z #' >"$T/ci.log"
  run python3 "$FIRST" file "$T/ci.log"
  [[ "$output" == *"picked no line"* ]]
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  echo '[]' >"$T/bin/answer.json"
  with_stub file "$T/ci.log" --ask "what failed?"
  [[ "$output" == *"nothing found in what it read (this does not mean nothing failed)"* ]]
}
