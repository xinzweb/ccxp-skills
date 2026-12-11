#!/usr/bin/env bash
# rulebook-path.sh: print the effective customer rule book path, or print nothing when none is configured.
# The one reader of the key, shared by the ccxp-agent persona and the hooks (T20261112-143063 slice 1).
#   Source 1: CCXP_RULEBOOK_FILE (env, wins; also the way tests inject a path)
#   Source 2: {"path": "<file>"} in <profile>/ccxp-rulebook.json (profile dir from _session/profile-dir.sh)
# A relative path resolves against CCXP_RULEBOOK_BASE, else the git top level of the cwd, else the cwd.
# Always exits 0; unset, empty, unreadable or malformed config means no output (generic users see no change).
# Read-only: never creates or touches the rule book or the config file. See agent-pairing/rulebook.md.
set -uo pipefail

function rulebook-configured-path() {
  local dir cfg p=""
  if [ -n "${CCXP_RULEBOOK_FILE:-}" ]; then
    printf '%s' "$CCXP_RULEBOOK_FILE"
    return 0
  fi
  # shellcheck source=/dev/null
  [ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"
  dir="${CCXP_PROFILE_DIR:-}"
  [ -n "$dir" ] || return 0
  cfg="$dir/ccxp-rulebook.json"
  [ -f "$cfg" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  p=$(jq -r 'if (type == "object") and ((.path | type) == "string") then .path else "" end' "$cfg" 2>/dev/null) || p=""
  printf '%s' "$p"
}

function rulebook-path() {
  local p base
  p=$(rulebook-configured-path)
  [ -n "$p" ] || return 0
  # shellcheck disable=SC2088  # literal ~ patterns are intended
  case "$p" in
    "~") p="${HOME:-}" ;;
    "~/"*) p="${HOME:-}/${p#"~/"}" ;;
  esac
  # shellcheck disable=SC2088  # literal ~ patterns are intended
  case "$p" in
    /*) ;;
    *)
      base="${CCXP_RULEBOOK_BASE:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
      p="${base%/}/$p"
      ;;
  esac
  printf '%s\n' "$p"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  rulebook-path "$@"
fi
