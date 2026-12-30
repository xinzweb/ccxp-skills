#!/usr/bin/env bash
# PreToolUse hook (matcher: Agent): refuses a new job beyond the throttling mode's degree of parallelism (GREEN none, AMBER 1, RED 0, owner cap; T20261217-295622, T20261220-399715).
# Only a call whose description starts with a job number (`#<n> title`, the persona's rule for a dispatched job) is gated, and that job's own ledger
# row is not counted: a job's helper subagents (`[#<n>] ...`), Explore calls without a number and other sessions are never blocked.
# SendMessage (resuming a job) is another tool and never reaches this hook. Deny is a JSON permissionDecision on stdout (exit 0);
# fails OPEN: anything unexpected prints nothing and allows the call.
# A call the gate lets through then passes agent-pairing/scripts/dispatch-guard.sh: a numbered job needs its brief, checks and
# ledger row (T20261230-129241).
set -uo pipefail

function dop-hook() {
  local dir json desc job msg rc
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  json="$(cat)"
  command -v jq >/dev/null 2>&1 || return 0
  desc="$(jq -r '.tool_input.description // ""' <<<"$json" 2>/dev/null)" || return 0
  [[ "$desc" =~ ^#([0-9]+) ]] || return 0
  job="${BASH_REMATCH[1]}"
  msg="$(bash "$dir/../agent-pairing/scripts/dop-gate.sh" check --job "$job" 2>/dev/null)"; rc=$?
  if [[ $rc -ne 10 || -z "$msg" ]]; then
    bash "$dir/../agent-pairing/scripts/dispatch-guard.sh" <<<"$json" 2>/dev/null || true
    return 0
  fi
  jq -nc --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: ($m + ". Queue this job: `ledger.sh queue add <n> \"<title>\" --context <file> --agent <type/model> --class <c> --prompt-stdin` (the HUD then shows ⏳), and when a running job finishes and the gate has a slot, `ledger.sh queue pop` and dispatch it (SendMessage to resume an existing job stays allowed). A job registered by dispatch.sh goes back with `dispatch.sh requeue '"$job"'`.")}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dop-hook "$@"
fi
