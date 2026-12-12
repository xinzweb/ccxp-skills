#!/usr/bin/env bash
# PreToolUse hook (matcher: Skill). Returns permissionDecision "ask" when the
# model calls a skill listed in ask-skills.txt (`name`, or `name:verb` to ask
# only when the first word of the call's args is `verb`, as `task:track`);
# silent (exit 0 = no opinion) otherwise. Typed `/skill` never reaches this hook (verified, T20261012-352228).
set -euo pipefail

# Extract tool_input.skill (+ args) from the hook's stdin JSON (jq, else python3).
# Prints the skill name, then the first word of tool_input.args (lower-cased,
# empty when args is absent or not a string), pipe-separated.
function skill-and-verb() {
  local json="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -r '[(.tool_input.skill // ""),
            ((.tool_input.args // "") | if type == "string" then (ascii_downcase | [scan("[^ \\t\\r\\n]+")] | .[0] // "") else "" end)]
           | join("|")' <<<"$json"
  else
    python3 -c 'import json,sys
ti=json.load(sys.stdin).get("tool_input") or {}
a=ti.get("args")
s=ti.get("skill")
w=a.lower().split() if isinstance(a,str) else []
print((s if isinstance(s,str) else "")+"|"+(w[0] if w else ""))' <<<"$json"
  fi
}

# Is skill $1 (bare or `plugin:name`) with first arg $2 listed in $3? Always
# exit 0; prints "yes" on a hit. A line is `name` (any args) or `name:verb`
# (only when the first word of the args is exactly `verb`, e.g. `task:track`).
function listed() {
  local name="${1##*:}" verb="$2" file="$3" line
  [[ -r "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line//[[:space:]]/}"
    [[ -n "$line" ]] || continue
    if [[ "$line" == *:* ]]; then
      line="${line%%:*}:$(tr '[:upper:]' '[:lower:]' <<<"${line#*:}")"
      if [[ "${line%%:*}" == "$name" && "${line#*:}" == "$verb" && -n "$verb" ]]; then echo yes; return 0; fi
    elif [[ "$line" == "$name" ]]; then echo yes; return 0
    fi
  done <"$file"
}

function skill-ask() {
  local dir json name verb label
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  json="$(cat)"
  IFS="|" read -r name verb <<<"$(skill-and-verb "$json")" || true
  [[ -n "${name:-}" ]] || return 0
  if [[ "$(listed "$name" "${verb:-}" "$dir/ask-skills.txt")" == yes ]]; then
    label="${name##*:}"
    # A scoped entry names the verb the model is about to run.
    [[ "$(listed "$name" "" "$dir/ask-skills.txt")" == yes || -z "${verb:-}" ]] || label="$label $verb"
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"The model wants to run the /%s skill. Approve to let it run."}}\n' "$label"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill-ask "$@"
fi
