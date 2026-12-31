#!/usr/bin/env bats
# The guard on the Agent tool (T20261230-129241): hooks/dop-hook.sh with agent-pairing/scripts/dispatch-guard.sh.
# A numbered dispatch `#<n> ...` needs its row in this session's ledger, a non-empty brief and bound checks (or a reason).

load test_helper
HOOK="$REPO_ROOT/hooks/dop-hook.sh"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_HUD_CACHE_DIR="$T/cache" CCXP_LEDGER_FILE="$T/ledger.json" CLAUDE_CONFIG_DIR="$T/profile"
  printf '{"checks":[{"id":"a","must":"m","run":["true"]}]}\n' >"$T/checks.json"
}

# hook <description> [extra tool_input/top-level jq]: a call of the dispatcher's main session (`claude --agent ccxp-agent`)
hook() {
  local json
  json="$(jq -nc --arg d "$1" '{tool_name: "Agent", agent_type: "ccxp-agent", tool_input: {description: $d, prompt: "x", subagent_type: "general-purpose"}}' | jq -c "${2:-.}")"
  run bash "$HOOK" <<<"$json"
}
why() { jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output"; }
allowed() { [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "refused: $output"; return 1; }; }
refused() { # <word>...
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$output")" = deny ] || { echo "not refused: $output"; return 1; }
  [ "$(why | wc -l | tr -d ' ')" = 1 ]
  local w
  for w in "$@"; do [[ "$(why)" == *"$w"* ]] || { echo "missing '$w' in: $(why)"; return 1; }; done
}
start() { # <n> [start args]
  local n="$1"; shift
  echo "the brief" | bash "$LEDGER" start "$n" "Fix it" --agent general-purpose/sonnet --prompt-stdin "$@" >/dev/null 2>&1
}
other() { echo "the brief" | bash "$LEDGER" start 1 "Other" --agent general-purpose/sonnet --no-checks t --prompt-stdin >/dev/null 2>&1; }

@test "registered, with a brief and bound checks: let through; with a --no-checks reason too" {
  start 3 --checks "$T/checks.json"
  hook "#3 Fix it"
  allowed
  start 4 --no-checks "a lookup"
  hook "#4 Fix it"
  allowed
}

@test "not registered in this session's ledger: refused, with the command that mends it" {
  other
  hook "#7 Fix it"
  refused "r7" "not registered" "dispatch.sh"
}

@test "a number only reserved with job next is not a registration" {
  bash "$LEDGER" job next >/dev/null
  hook "#1 Fix it"
  refused "r1" "not registered" "--number 1"
}

@test "no brief, an empty brief and a brief that is gone are refused" {
  bash "$LEDGER" start 2 "Fix it" --no-checks t >/dev/null 2>&1
  hook "#2 Fix it"
  refused "r2" "brief" "dispatch.sh"
  start 3 --no-checks t
  : >"$T/ccxp-prompts/3.md"
  hook "#3 Fix it"
  refused "r3" "brief"
  unlink "$T/ccxp-prompts/3.md"
  hook "#3 Fix it"
  refused "r3" "brief"
}

@test "no bound checks and no reason: refused" {
  start 5
  hook "#5 Fix it"
  refused "r5" "acceptance checks" "checks bind 5"
}

@test "a queued job is not dispatched by hand: the refusal names dispatch.sh pop" {
  echo p | bash "$LEDGER" queue add 6 "Later" --agent general-purpose/sonnet --prompt-stdin --no-checks t >/dev/null 2>&1
  hook "#6 Later"
  refused "r6" "queued" "dispatch.sh pop"
}

@test "helpers, unnumbered agents, Explore and Plan and calls from inside a sub-agent are let through" {
  other
  hook "[#7] Review the diff"
  allowed
  hook "Find the config file"
  allowed
  hook "#7 Look around" '.tool_input.subagent_type = "Explore"'
  allowed
  hook "#7 Plan it" '.tool_input.subagent_type = "Plan"'
  allowed
  hook "#7 Fix it" '.agent_id = "a1b2" | .agent_type = "general-purpose"'
  allowed
}

@test "the dispatcher run with --agent has agent_type but no agent_id and is guarded" {
  other
  hook "#7 Fix it" '.agent_type = "ccxp-agent"'
  refused "r7"
}

@test "a resumed job is let through" {
  start 8
  bash "$LEDGER" resumed 8
  hook "#8 Fix it"
  allowed
}

@test "an autopilot cycle row needs no brief and no checks" {
  bash "$LEDGER" start 9 "autopilot cycle s1" --flags autopilot >/dev/null 2>&1
  hook "#9 autopilot cycle"
  allowed
}

@test "a session without a ledger is let through" {
  hook "#7 Fix it"
  allowed
}

@test "an error inside the guard lets the call through: a broken ledger, garbage input, a missing script" {
  echo 'not json' >"$CCXP_LEDGER_FILE"
  hook "#7 Fix it"
  allowed
  run bash "$HOOK" <<<'garbage'
  allowed
  other
  mkdir -p "$T/copy/hooks" "$T/copy/agent-pairing/scripts"
  cp "$HOOK" "$T/copy/hooks/"
  run bash "$T/copy/hooks/dop-hook.sh" <<<'{"tool_input":{"description":"#7 Fix it"}}'
  allowed
}

@test "the one off switch: CCXP_DISPATCH_GUARD=0" {
  other
  CCXP_DISPATCH_GUARD=0 hook "#7 Fix it"
  allowed
}

@test "the gate's own refusal still comes first and names the way to the queue" {
  export HUD_RATE_NOW=$((1800000000 + 4500))
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  printf '{"version":1,"written_at":%s,"five_hour":{"used_percentage":50,"resets_at":%s}}\n' "$HUD_RATE_NOW" $((1800000000 + 18000)) >"$CCXP_HUD_CACHE_DIR/rate-limits.json"
  start 3 --no-checks t
  hook "#3 Fix it"
  refused "RED: no new jobs" "dispatch.sh requeue 3"
}

@test "an autopilot cycle is let through before its row exists" {
  other
  hook "#5 autopilot cycle"
  allowed
}

@test "only the autopilot's own cycle title passes without a row" {
  other
  hook "#5 autopilot cycle s2"
  allowed
  hook "#6 autopilot cycle cap fix"
  refused "r6" "not registered"
}

@test "outside the dispatcher, a description about an issue or PR number is an ordinary call" {
  other
  hook "#42 review the PR" 'del(.agent_type)'
  allowed
  hook "#42 review the PR" '.agent_type = "my-reviewer"'
  allowed
  bash "$LEDGER" job next >/dev/null
  hook "#2 fix the issue" 'del(.agent_type)'
  allowed
}

@test "outside the dispatcher, a call that says it is that job is still checked" {
  other
  hook "#7 Fix it" 'del(.agent_type) | .tool_input.prompt = "You are job #7 \"Fix it\". Read the brief."'
  refused "r7" "not registered"
  hook "#8 Fix it" 'del(.agent_type) | .tool_input.prompt = "Run: bash /x/ledger.sh start 8 \"Fix it\""'
  refused "r8" "not registered"
  hook "#7 Fix it" '.agent_type = "ccxp-skills:ccxp-agent"'
  refused "r7" "not registered"
}
