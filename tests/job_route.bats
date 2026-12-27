#!/usr/bin/env bats
# Routing by script (T20261226-712038): agent-pairing/scripts/job-route.py behind `ledger.sh start` and `queue add`.
# A copy of the tree with a stub usage-mode.sh; a try is the file local-job.py --for writes (its own test: local_job.bats).

load test_helper
setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_ROUTE="" CCXP_LOCAL_REMIND=1 CCXP_LEDGER_FILE="$T/ledger.json" CLAUDE_CONFIG_DIR="$T/profile" CCXP_PROFILE_DIR="$T/profile"
  export CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_HUD_CACHE_DIR="$T/cache"
  mkdir -p "$T/fake/agent-pairing/scripts" "$T/fake/hud" "$T/profile" "$T/ledger.json.tries"
  cp -R "$REPO_ROOT/hud/scripts" "$T/fake/hud/"
  cp -R "$REPO_ROOT/_session" "$T/fake/"
  cp "$REPO_ROOT"/agent-pairing/scripts/{job-route.py,local-job.py,local_direct.py,acceptance.py} "$T/fake/agent-pairing/scripts/"
  LEDGER="$T/fake/hud/scripts/ledger.sh"
  echo '{}' >"$T/local.json"
  mode AMBER
}
mode() { printf '#!/bin/bash\necho %s\n' "$1" >"$T/fake/agent-pairing/scripts/usage-mode.sh"; }
start() { local n="$1"; shift; echo "brief of $n" | bash "$LEDGER" start "$n" job --agent general-purpose/sonnet --no-checks t --prompt-stdin "$@" 2>&1; }
queue() { local n="$1"; shift; echo p | bash "$LEDGER" queue add "$n" job --agent general-purpose/sonnet --no-checks t --prompt-stdin "$@" 2>&1; }
tried() { printf '{"by":99,"kind":"%s","state":"%s"}\n' "$2" "$3" >"$T/ledger.json.tries/$1.json"; }
rows() { jq -r '[.running[].job] | join(",")' "$T/ledger.json" 2>/dev/null; }

@test "a local class in AMBER without a try is refused, names the command, and leaves nothing behind" {
  run start 1 --class lookup
  [ "$status" -eq 4 ]
  [[ "$output" == *"r1 is class lookup, which goes to the local lane first in AMBER"* ]]
  [[ "$output" == *"local-job.py run --for 1 --kind lookup"* && "$output" == *"--checks <checks-file>"* ]]
  run start 2 --class extract
  [[ "$output" == *"--checks <checks-file> --expect <number of items>"* ]]
  [ -z "$(rows)" ] && [ ! -e "$T/ccxp-prompts/1.md" ]
  mode RED
  run queue 1 --class lookup
  [ "$status" -eq 4 ]
  [ "$(jq -r '(.queued // []) | length' "$T/ledger.json" 2>/dev/null || echo 0)" = 0 ]
}

@test "with a try for the job it starts: passed, failed, unclear and a lane that was busy or down all count" {
  local n=1 state
  for state in passed failed unclear unavailable; do
    tried "$n" extract "$state"
    run start "$n" --class extract
    [ "$status" -eq 0 ] && [[ "$output" != *refused* ]]
    n=$((n + 1))
  done
  [ "$(rows)" = 1,2,3,4 ]
}

@test "code-small is local first and names local-code.py; switched off it passes like a Claude class" {
  run start 1 --class code-small
  [ "$status" -eq 4 ]
  [[ "$output" == *"local-code.py run --for 1 --dir <repo> --task <task-file>"* ]]
  tried 1 code-small failed
  run start 1 --class code-small
  [ "$status" -eq 0 ]
  echo '{"code": false}' >"$T/local.json"
  run start 2 --class code-small
  [ "$status" -eq 0 ] && [[ "$output" != *refused* ]]
}

@test "a try of another kind, another job or another state does not open the start" {
  tried 1 batch passed
  tried 3 lookup passed
  tried 2 lookup running
  run start 1 --class lookup
  [ "$status" -eq 4 ]
  run start 2 --class lookup
  [ "$status" -eq 4 ]
}

@test "--no-local opens a Claude class only" {
  run start 1 --class lookup --no-local "needs a shell"
  [ "$status" -eq 4 ] && [[ "$output" == *"--no-local opens only a Claude class"* ]]
  run start 1 --class status-probe --no-local "needs a shell"
  [ "$status" -eq 4 ]
  run start 1 --class code --no-local "needs a shell"
  [ "$status" -eq 0 ] && [[ "$output" != *"local lane"* ]]
}

@test "no class is refused with the list; a script class says to run the command; an unknown class is a usage error" {
  run start 1
  [ "$status" -eq 4 ] && [[ "$output" == *"needs a job class in AMBER"* && "$output" == *"lookup extract picture batch"* && "$output" == *"status-probe"* ]]
  run start 1 --class status-probe
  [ "$status" -eq 4 ] && [[ "$output" == *"script work: run the command yourself"* ]]
  run start 1 --class miscellaneous
  [ "$status" -eq 2 ] && [[ "$output" == *"unknown job class"* ]]
  run start 1 --class code
  [ "$status" -eq 0 ] && [ "$(rows)" = 1 ]
}

@test "a dispatch without a prompt is one too (--agent); a job's own start line is not" {
  run bash "$LEDGER" start 1 job --flags autopilot --agent general-purpose/sonnet
  [ "$status" -eq 4 ]
  run bash "$LEDGER" start 1 job --context "$T/c.md"
  [ "$status" -eq 0 ] && [ "$(rows)" = 1 ]
}

@test "GREEN: nothing is refused and nothing is said" {
  mode GREEN
  local n=1 class
  for class in lookup status-probe code; do
    run start "$n" --class "$class"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    n=$((n + 1))
  done
  run start 4
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "the off switch (CCXP_ROUTE=0 or route:false) brings back the note, and no lane means nothing at all" {
  CCXP_ROUTE=0 run start 1 --class lookup
  [ "$status" -eq 0 ] && [[ "$output" == *"AMBER: can the local lane do r1"* ]]
  echo '{"route": false}' >"$T/local.json"
  run start 2
  [ "$status" -eq 0 ] && [[ "$output" == *"AMBER: can the local lane do r2"* ]]
  [ ! -e "$T/state/route.jsonl" ]
  run python3 "$T/fake/agent-pairing/scripts/local-job.py" hud-jobs
  [[ "$output" == *'"claude_today": null'* ]]                      # off: no share to show
  rm "$T/local.json"
  run start 3
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "the scorecard counts the classes, the tries, the overrides and the refusals; no title, prompt or reason is kept" {
  start 1 --class lookup || true
  tried 1 lookup passed
  start 1 --class lookup
  start 2 --class code --no-local "secret reason"
  queue 3 --class code
  run bash "$LEDGER" checks score
  [ "$status" -eq 0 ]
  [[ "$output" == *"3 job(s) to Claude (code 2, lookup 1)"* ]]
  [[ "$output" == *"local try first: 1 (passed 1); overrides with --no-local: 1; refused: 1"* ]]
  run grep -c 'secret reason\|brief of\|"title"' "$T/state/route.jsonl"
  [ "$output" = 0 ]
  run python3 "$T/fake/agent-pairing/scripts/local-job.py" hud-jobs
  [[ "$output" == *'"claude_today": 2'* ]]                          # job 3 still waits in the queue
}

claude_today() { python3 "$T/fake/agent-pairing/scripts/local-job.py" hud-jobs | jq .claude_today; }

@test "a queued Claude job counts once it is started: by queue pop, or by its own start line; a dropped one never" {
  queue 1 --class code
  queue 2 --class review
  queue 3 --class docs
  [ "$(claude_today)" = 0 ]
  run bash "$LEDGER" start 1 job --thread no-such-thread               # a start that fails did not start the job
  [ "$status" -eq 2 ]
  [ "$(claude_today)" = 0 ]
  bash "$LEDGER" queue drop 3
  bash "$LEDGER" queue pop >/dev/null
  [ "$(claude_today)" = 1 ]
  bash "$LEDGER" start 1 job --context "$T/c.md"                      # the popped job's own start line: counted once
  [ "$(claude_today)" = 1 ]
  bash "$LEDGER" start 2 job --context "$T/c.md"                      # started without a pop
  [ "$(claude_today)" = 2 ]
  bash "$LEDGER" start 4 job --context "$T/c.md"                      # never dispatched through the gate: nothing to count
  [ "$(claude_today)" = 2 ]
  run bash "$LEDGER" checks score
  [[ "$output" == *"3 job(s) to Claude (code 1, review 1, docs 1)"* ]]  # the scorecard keeps counting dispatches
}

@test "every class of the table is one word pick-model or the local lane knows, and the doc names each" {
  run python3 "$REPO_ROOT/agent-pairing/scripts/job-route.py" classes
  [ "$status" -eq 0 ]
  local class
  while read -r class _; do
    grep -q "\`$class\`" "$REPO_ROOT/agent-pairing/local-lane.md" || { echo "not in local-lane.md: $class"; return 1; }
  done <<<"$output"
}
