#!/usr/bin/env bash
# The terminal bell (hooks/bell.md). A hook has no terminal, so it returns {"terminalSequence": "\u0007"} and Claude Code
# writes it. Modes: start (UserPromptSubmit: note when and why the turn began), ring (Stop and Notification: the first
# bell), again (the second entry of the same two events: the second bell, a moment later, only when the owner must decide).
# The rule itself is hooks/bell.jq. Off switch: CCXP_BELL=0. Silent in headless and detached sessions and for a sub-agent's own answers.
# Best effort: anything missing or broken means silence and exit 0, so deliberately no `set -e`.
set -uo pipefail

# shellcheck source=/dev/null
[ -r "${BASH_SOURCE[0]%/*}/../_session/profile-dir.sh" ] && . "${BASH_SOURCE[0]%/*}/../_session/profile-dir.sh"

# No one hears a headless (`claude -p`, the SDK) or a detached (`claude --bg`) session.
function bell-unheard() {
  [[ "${CLAUDE_CODE_SESSION_ATTENDED:-1}" == 0 || "${CLAUDE_CODE_ENTRYPOINT:-cli}" != cli ||
    -n "${CLAUDE_JOB_DIR:-}" || "${CLAUDE_CODE_SESSION_KIND:-}" == bg ]]
}

# 1 when the notification of a background command carries only findings of the idle watcher (idle-watch.sh): a wake.
function bell-watcher-note() {
  local json="$1" file line n=0
  [[ "$json" == *"<task-notification>"* && "$json" =~ \<output-file\>([^\<\"\\]+)\</output-file\> ]] || return 1
  file="${BASH_REMATCH[1]}"
  [[ -f "$file" && -s "$file" ]] || return 1
  # read in the shell, no pipeline: the first other line decides, and a huge output costs 40 short reads at most
  while IFS= read -r -n 400 line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^(ci-failure|routine-due|usage-mode|bus-notes|alerts-check|check-broken)(\ |$) || "$line" =~ ^[[:space:]]*$ ]] || return 1
    ((++n < 40)) || break
  done <"$file"
  return 0
}

function bell-lock() {
  local i
  for ((i = 0; i < 50; i++)); do
    mkdir "$1" 2>/dev/null && return 0
    # a hook that was killed leaves its lock behind: after a minute it is nobody's
    [[ "$i" == 0 && -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]] && rmdir "$1" 2>/dev/null && continue
    sleep 0.02
  done
  return 1
}

function bell() {
  local mode="${1:-}" role json sid dir file watcher=0 out bells state tmp gap limit
  case "$mode" in start) role=0 ;; ring) role=1 ;; again) role=2 ;; *) return 0 ;; esac
  command -v jq >/dev/null 2>&1 || return 0
  bell-unheard && return 0
  # the switch is read at the moment of ringing
  [[ "$role" != 0 ]] && case "${CCXP_BELL:-1}" in 0 | off | no | false) return 0 ;; esac

  json=""
  IFS= read -r -d '' -t 2 json
  [[ "$json" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9_-][A-Za-z0-9._-]*)\" ]] || return 0
  sid="${BASH_REMATCH[1]}"
  dir="${CCXP_BELL_STATE_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/state/bell}}"
  [[ -n "$dir" ]] || return 0
  umask 077
  mkdir -p "$dir" 2>/dev/null || return 0
  file="$dir/$sid.json"
  if [[ "$role" == 0 ]]; then
    find "$dir" -maxdepth 1 -type f -name '*.json' -mtime +7 -delete 2>/dev/null
    bell-watcher-note "$json" && watcher=1
  fi
  limit="${CCXP_BELL_SECONDS:-60}"
  [[ "$limit" =~ ^[0-9]{1,6}$ ]] || limit=60

  bell-lock "$dir/$sid.lock" || return 0
  local old=/dev/null
  [[ -f "$file" ]] && old="$file"
  out="$(printf '%s' "$json" | jq -rn --rawfile old "$old" --arg role "$role" --arg now "${CCXP_BELL_NOW:-}" \
    --arg watcher "$watcher" --argjson limit "$((10#$limit))" -f "${BASH_SOURCE[0]%/*}/bell.jq" 2>/dev/null)" || out=""
  bells="${out%%$'\n'*}"
  state="${out#*$'\n'}"
  if [[ "$bells" =~ ^[012]$ && -n "$state" ]]; then
    tmp="$file.$$"
    { printf '%s\n' "$state" >"$tmp" && mv -f "$tmp" "$file"; } 2>/dev/null || bells=0
  else
    bells=0
  fi
  rmdir "$dir/$sid.lock" 2>/dev/null

  [[ "$role" != 0 && "$bells" -ge "$role" ]] || return 0
  if [[ "$role" == 2 ]]; then
    # long enough that mosh puts the two bells in two frames and a terminal plays two sounds
    gap="${CCXP_BELL_GAP:-0.4}"
    [[ "$gap" =~ ^[0-9]*\.?[0-9]+$ ]] || gap=0.4
    sleep "$gap"
  fi
  printf '%s\n' '{"terminalSequence":"\u0007"}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  bell "$@" 2>/dev/null
  exit 0
fi
