#!/usr/bin/env bats
# Tests for the degree-of-parallelism limit of the throttling mode (T20261217-295622): dop-gate.sh, hooks/dop-hook.sh, job-launch.sh.
# GREEN no cap, AMBER 1 job at a time, RED 0 (no override), owner cap (T20261220-399715); SendMessage never reaches the hook; every failure fails open.

load test_helper
GATE="$REPO_ROOT/agent-pairing/scripts/dop-gate.sh"
HOOK="$REPO_ROOT/hooks/dop-hook.sh"
LAUNCH="$REPO_ROOT/agent-pairing/scripts/job-launch.sh"
S=1800000000

setup() {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  export HUD_RATE_NOW=$((S + 4500))
  export CCXP_DISPATCH_GUARD=0   # the gate alone here; the check of a job's parts is tests/dispatch_guard.bats
}

# usage MODE: a rate cache whose DAY window is in that mode at S+4500 (40%/h burn: AMBER at 1:00, RED at 1:15)
usage() {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  local used resets=$((S + 18000))
  case "$1" in
    GREEN) used=10 ;;
    AMBER) used=47 ;;   # 1:15 in, 47%: rate 37.6%/h, fill 4.7 vs marker 5.3
    RED) used=50 ;;
  esac
  printf '{"version":1,"written_at":%s,"five_hour":{"used_percentage":%s,"resets_at":%s}}\n' "$HUD_RATE_NOW" "$used" "$resets" >"$CCXP_HUD_CACHE_DIR/rate-limits.json"
  [ "$(bash "$REPO_ROOT/agent-pairing/scripts/usage-mode.sh" --no-write)" = "$1" ]
}

# running N [extra-row-json]: a ledger with N running jobs numbered 1..N
running() {
  local n="$1" i rows=()
  for ((i = 1; i <= n; i++)); do rows+=("{\"job\":$i,\"title\":\"t$i\",\"flags\":\"\"}"); done
  printf '{"running":[%s]}\n' "$(IFS=,; echo "${rows[*]:-}")" >"$CCXP_LEDGER_FILE"
}

@test "GREEN: no cap at 0, 1, 2 or 3 running jobs" {
  usage GREEN
  for n in 0 1 2 3; do running $n; run bash "$GATE" check; [ "$status" -eq 0 ]; [ -z "$output" ]; done
  run bash "$GATE" limit; [ "$output" = unlimited ]
}

@test "AMBER: 0 running allows, 1, 2 and 3 are refused with the message" {
  usage AMBER
  running 0; run bash "$GATE" check; [ "$status" -eq 0 ]
  for n in 1 2 3; do running $n; run bash "$GATE" check; [ "$status" -eq 10 ]; [ "$output" = "AMBER: 1 job at a time, queued" ]; done
  run bash "$GATE" limit; [ "$output" = 1 ]
}

@test "RED: DOP 0, every check is refused at any running count, the message says no new jobs" {
  usage RED
  for n in 0 1 2 3; do running $n; run bash "$GATE" check; [ "$status" -eq 10 ]; [ "$output" = "RED: no new jobs, queued" ]; done
  run bash "$GATE" limit; [ "$output" = 0 ]
}

@test "RED has no override: autopilot rows, the job's own row, no ledger and a cap change nothing" {
  usage RED
  printf '{"running":[{"job":7,"flags":"autopilot"}]}\n' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check --job 7; [ "$status" -eq 10 ]
  run bash "$GATE" check --job 8; [ "$status" -eq 10 ]
  CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/none.json" run bash "$GATE" check; [ "$status" -eq 10 ]
  bash "$GATE" cap set 5 >/dev/null
  run bash "$GATE" check; [ "$status" -eq 10 ]; run bash "$GATE" limit; [ "$output" = 0 ]
}

@test "owner cap: lowers GREEN, never raises AMBER or RED, set/show/clear, bad values refused" {
  run bash "$GATE" cap show; [ "$output" = none ]
  run bash "$GATE" cap set 0; [ "$status" -eq 64 ]
  run bash "$GATE" cap set x; [ "$status" -eq 64 ]
  run bash "$GATE" cap set 2; [ "$status" -eq 0 ]; [ "$output" = 2 ]
  run bash "$GATE" cap show; [ "$output" = 2 ]
  usage GREEN
  run bash "$GATE" limit; [ "$output" = 2 ]
  running 1; run bash "$GATE" check; [ "$status" -eq 0 ]
  running 2; run bash "$GATE" check; [ "$status" -eq 10 ]; [ "$output" = "DOP cap 2: queued" ]
  usage AMBER; run bash "$GATE" limit; [ "$output" = 1 ]
  running 1; run bash "$GATE" check; [ "$output" = "AMBER: 1 job at a time, queued" ]
  run bash "$GATE" cap clear; [ "$output" = none ]
  usage GREEN; run bash "$GATE" limit; [ "$output" = unlimited ]
  printf 'junk\n' >"$CCXP_HUD_CACHE_DIR/dop-cap"; run bash "$GATE" limit; [ "$output" = unlimited ]   # a corrupt cap file is no cap
}

@test "the job being launched (its own row) and autopilot-flagged rows are not counted" {
  usage AMBER
  printf '{"running":[{"job":7,"flags":""},{"job":8,"flags":"autopilot"}]}\n' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check --job 7; [ "$status" -eq 0 ]
  run bash "$GATE" check --job 9; [ "$status" -eq 10 ]
  printf '{"running":[{"job":8,"flags":"autopilot,detached"}]}\n' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check; [ "$status" -eq 0 ]
}

@test "fails open: no rate data, a missing or corrupt ledger" {
  rm_cache() { mv "$CCXP_HUD_CACHE_DIR" "$CCXP_HUD_CACHE_DIR.gone" 2>/dev/null || true; }
  running 3
  run bash "$GATE" check; [ "$status" -eq 0 ]            # no rate data: GREEN
  usage AMBER
  printf 'not json' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check; [ "$status" -eq 0 ]
  CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/none.json" run bash "$GATE" check; [ "$status" -eq 0 ]
  run bash "$GATE" bogus; [ "$status" -eq 0 ] || [ "$status" -eq 64 ]
}

@test "hook: denies an Agent call beyond the limit, reads the job number from the description, allows within it" {
  usage RED
  running 1
  run bash "$HOOK" <<<'{"tool_name":"Agent","tool_input":{"description":"#2 Fix the thing","prompt":"x"}}'
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$output")" = deny ]
  [[ "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output")" == "RED: no new jobs, queued"* ]]
  running 0
  run bash "$HOOK" <<<'{"tool_name":"Agent","tool_input":{"description":"#1 first","prompt":"x"}}'   # RED: even the first job
  [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$output")" = deny ]
  usage AMBER
  running 1
  run bash "$HOOK" <<<'{"tool_name":"Agent","tool_input":{"description":"#1 own row","prompt":"x"}}'
  [ -z "$output" ]
}

@test "queued rows are not running: the gate counts started rows only, however many jobs are queued" {
  local L="$REPO_ROOT/hud/scripts/ledger.sh" ctx="$BATS_TEST_TMPDIR/c.md" i
  printf 'x\n' >"$ctx"
  usage AMBER
  bash "$L" start 1 "one" --context "$ctx"
  for i in 2 3 4 5; do printf 'p\n' | bash "$L" queue add $i "q$i" --context "$ctx" --agent general-purpose/sonnet --prompt-stdin >/dev/null; done
  [ "$(bash "$L" queue list | wc -l | tr -d ' ')" = 4 ]
  run bash "$GATE" check; [ "$status" -eq 10 ]; [ "$output" = "AMBER: 1 job at a time, queued" ]
  # a popped job is a started row and counts from then on (its own row is skipped when it is the one being launched)
  bash "$L" finish 1
  run bash "$GATE" check; [ "$status" -eq 0 ]
  run bash "$L" queue pop; [ "$status" -eq 0 ]
  run bash "$GATE" check --job 2; [ "$status" -eq 0 ]
  run bash "$GATE" check; [ "$status" -eq 10 ]
}

@test "hook: the refusal names ledger.sh queue add and queue pop" {
  usage RED
  running 1
  run bash "$HOOK" <<<'{"tool_name":"Agent","tool_input":{"description":"#2 Fix the thing","prompt":"x"}}'
  local why; why="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output")"
  [[ "$why" == "RED: no new jobs, queued"* ]]
  [[ "$why" == *"ledger.sh queue add"* ]]
  [[ "$why" == *"ledger.sh queue pop"* ]]
}

@test "hook: AMBER allows the first job, refuses the second; garbage input and GREEN print nothing" {
  usage AMBER
  running 0; run bash "$HOOK" <<<'{"tool_input":{"description":"#2 b"}}'; [ -z "$output" ]
  running 1; run bash "$HOOK" <<<'{"tool_input":{"description":"#3 c"}}'; [[ "$output" == *"AMBER: 1 job at a time, queued"* ]]
  run bash "$HOOK" <<<'garbage'; [ "$status" -eq 0 ]; [ -z "$output" ]
  usage GREEN; running 3; run bash "$HOOK" <<<'{"tool_input":{"description":"#4 d"}}'; [ -z "$output" ]
}

@test "hook: only a numbered job dispatch is gated; a job's helper subagents and numberless calls pass; reserved rows and a bare --job" {
  usage AMBER
  running 1
  run bash "$HOOK" <<<'{"tool_input":{"description":"[#1] helper of a job"}}'; [ -z "$output" ]
  run bash "$HOOK" <<<'{"tool_input":{"description":"look something up"}}'; [ -z "$output" ]
  printf '{"running":[{"job":1,"title":"(reserved)","flags":""}]}\n' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check --job 2; [ "$status" -eq 0 ]       # an abandoned reservation is not a running job
  run timeout 5 bash "$GATE" check --job; [ "$status" -eq 64 ]
}

@test "hooks.json wires the Agent matcher to dop-hook.sh" {
  run jq -r '.hooks.PreToolUse[] | select(.matcher == "Agent") | .hooks[0].command' "$REPO_ROOT/hooks/hooks.json"
  [[ "$output" == *"hooks/dop-hook.sh"* ]]
}

@test "job-launch.sh: refused with exit 4 and the message beyond the limit, before any launch" {
  usage RED
  running 1
  printf 'prompt\n' >"$BATS_TEST_TMPDIR/p.md"
  run bash "$LAUNCH" 5 "title" "$BATS_TEST_TMPDIR/p.md" --cwd "$BATS_TEST_TMPDIR"
  [ "$status" -eq 4 ]
  [[ "$output" == *"RED: no new jobs, queued"* ]]
}
