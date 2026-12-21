#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Denies a command that would print the whole
# environment (bare export, env, printenv, set, declare -x/-p, typeset, readonly,
# compgen -v, /proc/*/environ) and names the safe form: check one named variable
# with `[ -n "${VAR:-}" ] && echo set`. The analysis lives in env-guard.py, which
# reuses rm-guard.py's shell lexer and analyzer.
#
# - Deny is a JSON permissionDecision "deny" on stdout (exit 0), like rm-guard.sh.
# - Fails OPEN: no python3, a crash or an unparsable command prints one line on
#   stderr and allows the call.
# - Escape hatch: CCXP_ALLOW_ENV_DUMP=1 in the environment of the Claude Code process.
set -uo pipefail

function env-guard() {
  local dir out rc
  if [[ "${CCXP_ALLOW_ENV_DUMP:-}" == 1 ]]; then cat >/dev/null; return 0; fi
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if ! command -v python3 >/dev/null 2>&1; then
    cat >/dev/null
    echo "env-guard: python3 not found; allowing the command" >&2
    return 0
  fi
  out="$(python3 -I "$dir/env-guard.py")"; rc=$?
  if (( rc != 0 )); then
    echo "env-guard: analyzer exited $rc; allowing the command" >&2
    return 0
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  env-guard "$@"
fi
