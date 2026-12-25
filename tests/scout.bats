#!/usr/bin/env bats
# Tests for agent-pairing/scripts/scout.py (T20261224-145829): the script check of a reading list, its bounded packet,
# the verdict, the scorecard and the self-off. A stub launcher stands in for the local model: no model, no network.

load test_helper
SCOUT="$REPO_ROOT/agent-pairing/scripts/scout.py"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_HUD_CACHE_DIR="$T/cache" CCXP_LEDGER_FILE="$T/ledger.json"
  export CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_SCOUT=1
  unset CCXP_SCORECARD_DIR
  mkdir -p "$T/work" "$T/bin"
  printf 'import os\ndef handle_request(event):\n    return route(event)\n}\n' >"$T/work/app.py"
  printf '# notes\nhandle_request is described here\n' >"$T/work/notes.md"
  printf 'ONLY-IN-ENV-FILE handle_request\n' >"$T/work/.env"
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  cat >"$T/bin/lane" <<'STUB'
#!/bin/bash
d="${0%/*}"
n=$(($(cat "$d/calls" 2>/dev/null || echo 0) + 1)); echo "$n" >"$d/calls"
printf '%s\n' "$*" >>"$d/args"; cat >"$d/question-$n"
[ -f "$d/refuse" ] && { echo "r$n failed reason=memory"; exit 9; }
a="$d/answer-$n"; [ -f "$a" ] || a="$d/answer-1"
echo "r7 done result=$a seconds=2.0 tokens=900 tool_calls=3"
STUB
  chmod +x "$T/bin/lane"
  cat >"$T/harness.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("scout", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
sys.exit(module.main(sys.argv[3:], launcher=[sys.argv[2]]))
PY
}

answer() { printf '%s\n' "$@" >"$T/bin/answer-1"; }
scout() { echo "change how a request is handled" | python3 "$T/harness.py" "$SCOUT" "$T/bin/lane" "$@"; }
run_scout() { run scout run --dir "$T/work" "$@"; }
packet() { cat "$T/state/scout/r7-packet.md"; }

@test "a line whose quote stands there passes and goes into the list" {
  answer 'app.py:2 | def handle_request(event):'
  run_scout --known app.py:3 --word handle_request --out "$T/list.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"places=1 failed=0"* ]]
  [[ "$output" == *"known=1/1"* ]]
  grep -qF -- "- app.py:2: def handle_request(event):" "$T/list.md"
}

@test "an invented quote, a bare brace and a missing file fail; a unique quote moves to its line" {
  answer 'app.py:2 | def handle_response(event):' 'app.py:2 | }' 'gone.py:1 | x = 1' \
    '- `app.py:1` | return route(event)'
  run_scout
  [[ "$output" == *"places=1 failed=3 moved=1"* ]]
  [[ "$output" == *"list=none"* ]]
  [[ "$output" == *"suggest=claude"* ]]
  [ "$status" -eq 10 ]
}

@test "a missed known place asks again once, narrower, and never sends its line" {
  answer 'notes.md:2 | handle_request is described here'
  run_scout --known app.py:2
  [[ "$output" == *"known=0/1 suggest=again"* ]]
  grep -q "search as usual" "$T/state/scout/r7-list.md"
  ! grep -q "app.py" "$T/bin/question-1"
  printf 'app.py:2 | def handle_request(event):\n' >"$T/bin/answer-2"
  run scout again 7
  [ "$status" -eq 0 ]
  [[ "$output" == *"known=1/1 suggest=pass"* ]]
  grep -q "find the others: notes.md:2" "$T/bin/question-2"
  ! grep -q "app.py" "$T/bin/question-2"
  run scout again 7
  [ "$status" -eq 10 ]
}

@test "a second try after a miss is not narrowed to the left-out files" {
  answer 'app.py:2 | def handle_request(event):'
  run_scout --known app.py:40 --word handle_request
  printf 'app.py:2 | def handle_request(event):\n' >"$T/bin/answer-2"
  run scout again 7
  grep -q "find the others: app.py:2" "$T/bin/question-2"
  grep -q "Look at these files too: notes.md" "$T/bin/question-2"
  ! grep -q "Look only in" "$T/bin/question-2"
}

@test "word-search hits the list neither has nor explains go up; a skip line explains; .env is never read" {
  answer 'app.py:2 | def handle_request(event):'
  run_scout --word handle_request
  [[ "$output" == *"uncovered=1"*"suggest=check"* ]]
  packet | grep -qF "notes.md:2"
  ! packet | grep -qF "ONLY-IN-ENV"
  answer 'app.py:2 | def handle_request(event):' 'skip: notes.md | only describes it'
  run_scout --word handle_request
  [[ "$output" == *"uncovered=0"*"suggest=pass"* ]]
}

@test "the packet stays under its cap" {
  local i
  for ((i = 0; i < 200; i++)); do echo "handle_request variant number $i in a file of its own" >"$T/work/f$i.txt"; done
  answer 'app.py:2 | def handle_request(event):'
  run_scout --word handle_request
  [ "$(wc -c <"$T/state/scout/r7-packet.md")" -le 4600 ]
  packet | grep -q "more not shown"
  packet | grep -q "^verdict:"
}

@test "second opinion: without a second model the left-out files are asked, and only differences go up" {
  answer 'app.py:2 | def handle_request(event):'
  cat >"$T/bin/lane" <<'STUB'
#!/bin/bash
d="${0%/*}"; cat >"$d/question"
case " $* " in *" --second "*) echo "r8 failed reason=second-model"; exit 2 ;; esac
a="$d/answer-1"; grep -q "Look only in" "$d/question" && a="$d/answer-2"
echo "r7 done result=$a seconds=2.0 tokens=900 tool_calls=3"
STUB
  printf 'notes.md:2 | handle_request is described here\n' >"$T/bin/answer-2"
  run_scout --word handle_request --second
  [[ "$output" == *"places=2"*"uncovered=0"* ]]
  packet | grep -A1 "only one of the two" | grep -q "notes.md:2"
  [[ "$output" == *"suggest=check"* ]]
}

@test "a private file stays out, failed lines too; an unreadable file costs nothing" {
  printf 'handle_request PRIVATE-MARKER\n' >"$T/work/credentials.json"
  printf 'handle_request\n' >"$T/work/locked.txt"
  chmod 000 "$T/work/locked.txt"
  ln -s credentials.json "$T/work/settings"
  answer 'credentials.json:1 | handle_request PRIVATE-MARKER' 'settings:1 | handle_request PRIVATE-MARKER' \
    'app.py:2 | def handle_request(event):' 'app.py:3 | return route(event)' 'app.py:1 | import os'
  run_scout --word handle_request
  chmod 600 "$T/work/locked.txt"
  [ "$status" -eq 0 ]
  ! grep -rq "PRIVATE-MARKER" "$T/state/scout/r7-list.md" "$T/state/scout/r7-packet.md"
}

@test "never blocks: lane says not now, or the switch is off" {
  answer 'app.py:2 | def handle_request(event):'
  touch "$T/bin/refuse"
  run_scout
  [ "$status" -eq 10 ]
  [[ "$output" == *"scout: none: the lane gave nothing (memory)"* ]]
  rm "$T/bin/refuse"
  CCXP_SCOUT=0 run_scout
  [ "$status" -eq 10 ]
  echo '{"scout": false}' >"$CCXP_LOCAL_CONFIG"
  CCXP_SCOUT="" run_scout
  [ "$status" -eq 10 ]
  [[ "$output" == *'"scout": false'* ]]
}

@test "on by default where the lane is set up, off where it is not" {
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  CCXP_SCOUT="" run scout on
  [ "$status" -eq 0 ]
  export CCXP_LOCAL_CONFIG="$T/none.json"      # no config file and no job so far
  CCXP_SCOUT="" run scout on
  [ "$status" -eq 10 ]; [[ "$output" == *"not set up"* ]]
  CCXP_SCOUT=1 run scout on                    # asked for by name
  [ "$status" -eq 0 ]
  mkdir -p "$CCXP_LOCAL_DIR/jobs"
  CCXP_SCOUT="" run scout on
  [ "$status" -eq 0 ]
}

@test "--append and --queued attach the list to the brief" {
  answer 'app.py:2 | def handle_request(event):'
  echo "the brief" >"$T/brief.md"
  run_scout --append "$T/brief.md"
  grep -q "^the brief" "$T/brief.md"
  grep -qF -- "- app.py:2:" "$T/brief.md"
  run_scout --queued 12
  [ "$status" -eq 10 ]
  echo "queued brief" | bash "$LEDGER" queue add 12 "a job" --agent general-purpose/sonnet --no-task test --prompt-stdin 2>/dev/null
  run_scout --queued 12
  [ "$status" -eq 0 ]
  local prompt
  prompt=$(bash "$LEDGER" queue list --json | jq -r '.[0].prompt')
  grep -q "^queued brief" "$prompt"
  grep -qF -- "- app.py:2:" "$prompt"
  grep -q -- "--wait 1800" "$T/bin/args"
}

@test "verdicts reach the scorecard; a third bad one of 20 switches off and tells the owner once" {
  answer 'app.py:2 | def handle_request(event):'
  run_scout
  run scout verdict 7 good
  [ "$status" -eq 0 ]
  run bash "$LEDGER" checks score
  [[ "$output" =~ local\ +scout\ +1\ +0 ]]
  local i
  for i in 1 2 3; do bash "$LEDGER" checks card $((100 + i)) --lane local --kind scout --verdict redone --reason meaning; done
  run_scout
  [ "$status" -eq 10 ]
  [[ "$output" == *"TELL THE OWNER"* ]]
  run_scout
  [ "$status" -eq 10 ]
  [[ "$output" != *"TELL THE OWNER"* ]]
  run scout reset
  run scout on
  [ "$status" -eq 0 ]
}
