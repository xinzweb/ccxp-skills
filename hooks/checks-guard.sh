#!/usr/bin/env bash
# PreToolUse hook (matcher: Read|Grep|Glob|Bash): a job does not read its acceptance checks by accident (T20261230-129241).
# Refuses a SUB-AGENT's call that names the sealed checks folder, a job checks file or `checks read`. The main session (no
# agent_id in the input; agent_type alone is also there for `claude --agent`) is let through. All agents run as one user, so
# this stops an accident and not intent (agent-pairing/delivery.md). Deny is a JSON permissionDecision on stdout (exit 0);
# fails OPEN: anything unexpected prints nothing and allows the call. Off switch: CCXP_CHECKS_GUARD=0.
set -uo pipefail

function checks-guard() {
  local json said
  [[ "${CCXP_CHECKS_GUARD:-1}" != 0 ]] || return 0
  json="$(cat)"
  # nearly every call ends here, before any process starts
  [[ "$json" == *'"agent_id"'* && ( "$json" == *checks* || "$json" == *ccxp-sealed* || "$json" == *acceptance.py* ) ]] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  # what names a place: a file, a path with its file filter, or a command; never the text a Grep looks for
  said="$(jq -r 'select((.agent_id // "") != "") | .tool_input as $i
    | if .tool_name == "Read" then $i.file_path // ""
      elif .tool_name == "Grep" then "\($i.path // "")/\($i.glob // "")"
      elif .tool_name == "Glob" then "\($i.path // "")/\($i.pattern // "")"
      else $i.command // "" end' <<<"$json" 2>/dev/null)" || return 0
  [[ -n "$said" ]] || return 0
  local folder='(state/ccxp-sealed($|[^A-Za-z0-9_-])|ccxp-sealed/(job|[*?{[]|$|[[:space:];|&)])|/ccxp-sealed($|[[:space:];|&)]))'
  local file='job([0-9]+|[0-9]*[*?]|[0-9]*\[[^]]*\]\*?)-checks-([0-9a-f]{4,}|[*?{[])'
  local globbed='ccxp-context/[^[:space:]]*([*?][^[:space:]]*checks|checks[^[:space:]]*[*?])'
  local read_cmd='((ledger\.sh|\$\{?L\}?)["'\'']?[[:space:]]+checks[[:space:]]+read|acceptance\.py["'\'']?[[:space:]]+read)[[:space:]]+([0-9$"'\'']|--ledger)'
  [[ "$said" =~ $folder || "$said" =~ $file || "$said" =~ $globbed || "$said" =~ $read_cmd ]] || return 0
  jq -nc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason:
    "Acceptance checks are not for a job to read: the dispatcher runs them after you finish. `ledger.sh checks show <n>` gives their number. Leave these files alone and go on with your task."}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  checks-guard "$@"
fi
