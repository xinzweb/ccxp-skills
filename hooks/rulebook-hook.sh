#!/usr/bin/env bash
# SessionStart and UserPromptSubmit hook: when the decisions log changed and a customer rule book is configured, tell the
# model once that a rule book export is pending (agent-pairing/scripts/rulebook-pending.sh). Read-mostly: it only writes the
# "already surfaced" stamp next to the marker. Silent (no output, exit 0) when no rule book is configured, nothing is
# pending, or anything fails. See agent-pairing/rulebook.md (T20261211-419206).
set -uo pipefail

function rulebook-hook() {
  command -v jq >/dev/null 2>&1 || return 0
  local here script json ev txt
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  script="$here/../agent-pairing/scripts/rulebook-pending.sh"
  [[ -f "$script" ]] || return 0
  json=$(cat 2>/dev/null) || json=''
  ev=$(jq -r '.hook_event_name // empty' <<<"$json" 2>/dev/null) || ev=''
  case "$ev" in SessionStart|UserPromptSubmit) ;; *) ev=UserPromptSubmit ;; esac
  txt=$(bash "$script" surface 2>/dev/null) || return 0
  [[ -n "$txt" ]] || return 0
  jq -cn --arg c "$txt" --arg e "$ev" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $c}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  rulebook-hook "$@" || true
  exit 0
fi
