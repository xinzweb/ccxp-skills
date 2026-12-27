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
  queue 2 --class review --no-local t
  queue 3 --class docs --no-local t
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

# ---- reading classes are split into steps (T20261227-136118) ----
@test "a reading class in AMBER or RED with no local step and no reason is refused, and the refusal names the steps that fit" {
  local n=1 class
  for class in docs research record-answers review; do
    run start "$n" --class "$class"
    [ "$status" -eq 4 ]
    [[ "$output" == *"r$n is class $class in AMBER"* && "$output" == *"--no-local"* ]]
    [[ "$output" == *"local-job.py run --for $n --kind <step>"* && "$output" == *"Steps that fit $class:"* ]]
    n=$((n + 1))
  done
  [[ "$output" == *"lookup"* && "$output" == *"batch"* && "$output" == *"picture"* ]]
  mode RED
  run queue 5 --class docs
  [ "$status" -eq 4 ] && [[ "$output" == *"extract"* ]]
  [ -z "$(rows)" ] && [ "$(jq -r '(.queued // []) | length' "$T/ledger.json" 2>/dev/null || echo 0)" = 0 ]
}

@test "one local step of any local kind opens a reading class, whatever came of it" {
  local n=1 pair
  for pair in extract:passed batch:failed lookup:unclear picture:unavailable batch:refused; do
    tried "$n" "${pair%:*}" "${pair#*:}"
    run start "$n" --class docs
    [ "$status" -eq 0 ] && [[ "$output" != *refused* ]]
    n=$((n + 1))
  done
  [ "$(rows)" = 1,2,3,4,5 ]
  tried 6 extract running        # not ended
  tried 7 code-small passed      # a change is no reading step
  run start 6 --class review
  [ "$status" -eq 4 ]
  run start 7 --class review
  [ "$status" -eq 4 ]
}

@test "a reason opens a reading class; a class that reads nothing needs neither; a refused file opens no local class" {
  run start 1 --class docs --no-local "no source file"
  [ "$status" -eq 0 ] && [[ "$output" != *refused* ]]
  run start 2 --class code
  [ "$status" -eq 0 ] && [[ "$output" != *refused* ]]
  tried 3 batch refused
  run start 3 --class batch
  [ "$status" -eq 4 ]
}

# held N JSON: a try file that keeps several steps, the last one failed
held() { printf '{"by":99,"kind":"lookup","state":"failed","why":"","kinds":%s}\n' "$2" >"$T/ledger.json.tries/$1.json"; }

@test "of several steps a passed one counts; a local class reads the try of its own kind" {
  held 1 '{"extract":{"state":"passed"},"lookup":{"state":"failed"}}'; start 1 --class docs
  held 2 '{"batch":{"state":"refused"},"lookup":{"state":"unavailable","why":"no-slot"}}'; start 2 --class review
  held 3 '{"batch":{"state":"passed"},"lookup":{"state":"failed"}}'; start 3 --class batch
  held 4 '{"batch":{"state":"refused"}}'
  run start 4 --class batch
  [ "$status" -eq 4 ]
  [ "$(jq -r .cause "$T/state/route.jsonl" | paste -sd, -)" = class,lane-busy,local-passed,refused ]
}

# ---- why a job went to Claude (T20261227-136118) ----
causes() { jq -r '.cause' "$T/state/route.jsonl" | paste -sd, -; }
today_causes() { python3 "$T/fake/agent-pairing/scripts/local-job.py" hud-jobs | jq -cS .causes_today; }
tried_why() { printf '{"by":99,"kind":"%s","state":"unavailable","why":"%s"}\n' "$2" "$3" >"$T/ledger.json.tries/$1.json"; }

@test "every line of the route log has a cause from the fixed list, never a title or a reason" {
  mode GREEN; start 1 --class docs
  mode AMBER
  start 2 --class code
  start 3 --class docs --no-local "secret reason"
  tried 4 extract passed; start 4 --class docs
  tried 5 lookup passed; start 5 --class lookup
  tried 6 lookup failed; start 6 --class lookup
  tried_why 7 extract no-slot; start 7 --class extract
  tried_why 8 batch unreachable; start 8 --class docs
  tried 9 batch refused; start 9 --class review
  echo '{"code": false}' >"$T/local.json"; start 10 --class code-small
  start 11 --class lookup || true
  [ "$(causes)" = green,class,no-local-step,class,local-passed,local-failed,lane-busy,lane-off,step-refused,lane-off,refused ]
  local listed
  listed=$(python3 -c 'import importlib.util,sys; s=importlib.util.spec_from_file_location("l",sys.argv[1]); m=importlib.util.module_from_spec(s); s.loader.exec_module(m); print(" ".join(m.CAUSES))' "$T/fake/agent-pairing/scripts/local-job.py")
  local c
  while read -r c; do [[ " $listed " == *" $c "* ]] || { echo "not listed: $c"; return 1; }; done < <(jq -r '.cause' "$T/state/route.jsonl")
  for c in $listed; do grep -q "'$c'" "$REPO_ROOT/hud/model.ts" || { echo "not in hud/model.ts: $c"; return 1; }; done
  run grep -c 'secret reason\|brief of' "$T/state/route.jsonl"
  [ "$output" = 0 ]
}

@test "checks score sums the causes and the HUD helper counts today's; a cause not on the list is not shown" {
  start 1 --class code
  start 2 --class code
  start 3 --class docs --no-local t
  start 4 --class lookup || true                                    # refused: not a job that went to Claude
  run bash "$LEDGER" checks score
  [[ "$output" == *"why Claude: class 2, no-local-step 1"* ]]
  [ "$(today_causes)" = '{"class":2,"no-local-step":1}' ]
  jq -nc --argjson ts "$(date +%s)" --arg day "$(date +%F)" \
    '{ts: $ts, day: $day, job: "x#9", class: "code", result: "claude", cause: "A PRIVATE TITLE"}' >>"$T/state/route.jsonl"
  run bash "$LEDGER" checks score
  [[ "$output" != *"PRIVATE"* && "$output" == *"not recorded 1"* ]]
  [ "$(today_causes)" = '{"class":2,"no-local-step":1}' ]
}

@test "a queued job that is dropped and queued again counts once: in the share, the scorecard and the causes" {
  local i
  for i in 1 2 3; do queue 1 --class code; bash "$LEDGER" queue drop 1; done
  queue 1 --class code
  [ "$(claude_today)" = 0 ] && [ "$(today_causes)" = '{}' ]
  bash "$LEDGER" queue pop >/dev/null
  queue 2 --class code; bash "$LEDGER" queue drop 2; queue 2 --class code; bash "$LEDGER" queue pop >/dev/null
  [ "$(claude_today)" = 2 ] && [ "$(today_causes)" = '{"class":2}' ]
  run bash "$LEDGER" checks score
  [[ "$output" == *"2 job(s) to Claude (code 2)"* && "$output" == *"why Claude: class 2"* ]]
}

@test "every class of the table is one word pick-model or the local lane knows, and the doc names each" {
  run python3 "$REPO_ROOT/agent-pairing/scripts/job-route.py" classes
  [ "$status" -eq 0 ]
  local class
  while read -r class _; do
    grep -q "\`$class\`" "$REPO_ROOT/agent-pairing/local-lane.md" || { echo "not in local-lane.md: $class"; return 1; }
  done <<<"$output"
}
