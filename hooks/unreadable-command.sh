#!/usr/bin/env bash
# PermissionRequest hook (matcher: Bash). Claude Code is about to ask the owner to
# approve a command. When nobody can judge that command at a glance (a long inline
# script, a heredoc that writes or runs code, eval, ...), this answers No and tells
# the agent to write it again. The rules live in unreadable-command.py.
#
# - Deny is a JSON decision {"behavior": "deny"} on stdout (exit 0), no interrupt.
# - It never answers "allow". A command it can read gets no answer, so the prompt
#   reaches the owner as before.
# - Its own faults are silent too: no python3, a crash or unreadable input prints
#   at most one line on stderr and leaves the prompt as it is.
# - Off switch: CCXP_UNREADABLE_DENY=0 in the environment of the Claude Code process.
set -uo pipefail

function unreadable-command() {
  local dir out rc
  if [[ "${CCXP_UNREADABLE_DENY:-}" == 0 ]]; then cat >/dev/null; return 0; fi
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if ! command -v python3 >/dev/null 2>&1; then
    cat >/dev/null
    echo "unreadable-command: python3 not found; no answer" >&2
    return 0
  fi
  out="$(python3 -I "$dir/unreadable-command.py")"; rc=$?
  if (( rc != 0 )); then
    echo "unreadable-command: analyzer exited $rc; no answer" >&2
    return 0
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  unreadable-command "$@"
fi
