#!/usr/bin/env bash
# PreToolUse hook (matcher: Agent): refuses a new job beyond the throttling mode's degree of parallelism (AMBER 2, RED 1; T20261217-295622).
# The job number comes from the call's description (`#<n> title`, the persona's rule) so the job's own ledger row is not counted.
# SendMessage (resuming a job) is another tool and never reaches this hook. Deny is a JSON permissionDecision on stdout (exit 0);
# fails OPEN: anything unexpected prints nothing and allows the call.
set -uo pipefail

function dop-hook() {
  local dir json desc job msg rc
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  json="$(cat)"
  command -v jq >/dev/null 2>&1 || return 0
  desc="$(jq -r '.tool_input.description // ""' <<<"$json" 2>/dev/null)" || return 0
  job=""
  [[ "$desc" =~ ^#([0-9]+) ]] && job="${BASH_REMATCH[1]}"
  msg="$(bash "$dir/../agent-pairing/scripts/dop-gate.sh" check ${job:+--job "$job"} 2>/dev/null)"; rc=$?
  [[ $rc -eq 10 && -n "$msg" ]] || return 0
  jq -nc --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: ($m + ". Queue this request, announce it, and start it when a running job finishes (SendMessage to resume an existing job stays allowed).")}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dop-hook "$@"
fi
