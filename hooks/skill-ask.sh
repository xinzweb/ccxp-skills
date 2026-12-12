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
            ((.tool_input.args // "") | if type == "string" then (ascii_downcase | split(" ") | map(select(length > 0)) | .[0] // "") else "" end)]
           | join("|")' <<<"$json"
  else
    python3 -c 'import json,sys
ti=json.load(sys.stdin).get("tool_input",{})
a=ti.get("args","")
w=a.lower().split() if isinstance(a,str) else []
print(ti.get("skill","")+"|"+(w[0] if w else ""))' <<<"$json"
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
    if [[ "$(grep -cE "^[[:space:]]*${label}:" "$dir/ask-skills.txt" 2>/dev/null || true)" != 0 && -n "${verb:-}" ]]; then
      label="$label $verb"
    fi
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"The model wants to run the /%s skill. Approve to let it run."}}\n' "$label"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill-ask "$@"
fi
