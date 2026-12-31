#!/usr/bin/env bash
# dispatch-guard.sh: the Agent hook's check that a numbered job has all its parts (T20261230-129241), called by hooks/dop-hook.sh.
# Reads the PreToolUse input on stdin. A dispatch `#<n> ...` needs its row in this session's ledger, a non-empty brief and bound
# acceptance checks (or the --no-checks reason); else it prints a deny with one line: what is missing and the command that
# mends it. A call is a dispatch when it comes from the dispatcher's main session (agent_type ccxp-agent) or its prompt says
# it is job <n> ("You are job #<n>", `ledger.sh start <n>`); elsewhere "#42 review the PR" is about an issue or PR number.
# Let through besides: calls from inside a sub-agent, helpers `[#<n>] ...`, agents without a number, Explore and Plan,
# resumed jobs, autopilot cycles (they carry no brief by design), a session without a ledger, and every error in here.
# Off switch: CCXP_DISPATCH_GUARD=0.
set -uo pipefail

function dispatch-guard() {
  local here json n file data row queued missing="" mend=""
  [[ "${CCXP_DISPATCH_GUARD:-1}" != 0 ]] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  json="$(cat)"
  n="$(jq -r 'select((.agent_id // "") == "") | select((.tool_input.subagent_type // "") | IN("Explore", "Plan") | not)
    | . as $in | .tool_input.description // "" | select(test("^#[0-9]+ autopilot cycle( s[0-9]+)?$") | not)
    | capture("^#(?<n>[0-9]{1,9})") | .n as $n
    | select(($in.agent_type // "" | test("(^|:)ccxp-agent$"))
        or ($in.tool_input.prompt // "" | test("You are job #\($n)([^0-9]|$)|ledger\\.sh\"? start \($n) ")))
    | $n' <<<"$json" 2>/dev/null)" || return 0
  [[ "$n" =~ ^[0-9]+$ ]] || return 0
  n=$((10#$n))
  local ledger="$here/../../hud/scripts/ledger.sh"
  file="$(bash "$ledger" file 2>/dev/null)" || return 0
  [[ -f "$file" ]] && jq -e '.running | type == "array"' "$file" >/dev/null 2>&1 || return 0
  data="$(bash "$ledger" show --all 2>/dev/null)" || return 0
  jq -e '.running | type == "array"' <<<"$data" >/dev/null 2>&1 || return 0
  row="$(jq -c --argjson n "$n" '[.running[] | select(.job == $n)][0] // empty' <<<"$data" 2>/dev/null)" || return 0
  local dispatch="bash $here/dispatch.sh"
  if [[ -z "$row" ]]; then
    queued="$(jq -r --argjson n "$n" '(.queued // []) | any(.job == $n)' <<<"$data" 2>/dev/null)" || return 0
    if [[ "$queued" == true ]]; then
      deny "r$n is queued, not running: take it with \`$dispatch pop\`."
    else
      deny "r$n is not registered in this session's ledger: start it with \`$dispatch --number $n --title .. --goal .. --repo .. --class .. --model .. --checks .. --authz <file|->\`."
    fi
    return 0
  fi
  jq -e '(.resumed // 0) > 0 or ((.flags // "") | split(",") | index("autopilot"))' <<<"$row" >/dev/null 2>&1 && return 0
  local prompt no_checks
  prompt="$(jq -r '.prompt // ""' <<<"$row" 2>/dev/null)" || return 0
  no_checks="$(jq -r '.no_checks // ""' <<<"$row" 2>/dev/null)" || return 0
  if [[ -z "$prompt" || ! -s "$prompt" ]]; then
    missing="a brief"
    mend="register it with its brief (\`$dispatch\` does; \`ledger.sh finish $n\` first)"
  fi
  if [[ -z "$no_checks" && ! -f "$file.checks/$n.json" ]]; then
    missing="${missing:+$missing and }acceptance checks"
    mend="${mend:+$mend; }bind checks (\`ledger.sh checks bind $n <file>\`) or say why not (\`ledger.sh start $n <title> --no-checks \"<why>\"\`)"
  fi
  [[ -z "$missing" ]] || deny "r$n has no $missing: $mend."
}

function deny() {
  jq -nc --arg m "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $m}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dispatch-guard "$@"
fi
