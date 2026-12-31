#!/usr/bin/env bash
# _session/profile-dir.sh — the ONE definition of "which Claude Code profile
# dir is this session running under" (T20261108-315759).
#
# Sets the plain variable CCXP_PROFILE_DIR once, at source time, and defines two
# functions. Resolution order, first match wins:
#   1. CLAUDE_CONFIG_DIR when set and non-empty (the running session is
#      authoritative; a named profile is used even before its dir exists)
#   2. this file's own LOGICAL absolute path when it lies under
#      <profile>/plugins/cache/ (hooks and cron run from the plugin cache and
#      may carry no CLAUDE_CONFIG_DIR); the LAST such segment splits it
#   3. $HOME/.claude — the legacy default, the only place that literal may live
#
# DELIBERATELY SIDE-EFFECT-FREE, like claimant-id.sh (ccxp_slot_file spawns one
# read-only session.sh, only when called): no `set`, no writes, no
# exports, tolerates an unset HOME. Only `cd`/`pwd` and string work at source
# time, so HUD polls and prompt hooks can source it. Bash-only (BASH_SOURCE).
#
# Callers read "$CCXP_PROFILE_DIR" directly on hot paths. A caller that cannot
# find this file leaves the variable empty and must skip its profile-dependent
# read or write — never guess ~/.claude.
#
# lint: _session/lint_profile_dir.sh fails on a bare ~/.claude elsewhere.

_ccxp_profile_dir_resolve() {
  local here p
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
    p="${CLAUDE_CONFIG_DIR}"
  else
    # No external dirname: this runs under restricted PATHs (tests/claimant_id.bats).
    here="${BASH_SOURCE[0]}"; case "$here" in */*) here="${here%/*}" ;; *) here="." ;; esac
    here="$(cd "$here" 2>/dev/null && pwd)" || here=""
    case "$here/" in
      */plugins/cache/*) p="${here%/plugins/cache/*}" ;;
      *) p="" ;;
    esac
    [ -n "$p" ] || p="${HOME:-}/.claude" # profile-dir-ok
  fi
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
  printf '%s' "$p"
}

CCXP_PROFILE_DIR="$(_ccxp_profile_dir_resolve)"

# The profile dir. Cheap: prints the value computed at source time.
ccxp_profile_dir() { printf '%s\n' "$CCXP_PROFILE_DIR"; }

# ccxp_slot_file <relative-name>: per-session isolation (T20261212-303878). Prints <slot>/<name> when the flag file
# <sessions>/.isolation exists and `_session/session.sh slot` resolves this caller; returns 1 with no output otherwise (flag
# absent, unresolved caller), so the caller keeps its legacy path: flag absent stays byte-identical. Never creates anything.
ccxp_slot_file() {
  local sd="${CCXP_SESSIONS_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/ccxp-sessions}}" here slot
  [ -n "$sd" ] && [ -f "$sd/.isolation" ] || return 1
  here="${BASH_SOURCE[0]}"; case "$here" in */*) here="${here%/*}" ;; *) here="." ;; esac
  slot=$(CCXP_SESSIONS_DIR="$sd" bash "$here/session.sh" slot 2>/dev/null) && [ -n "$slot" ] || return 1
  printf '%s/%s' "$slot" "${1:?ccxp_slot_file: name}"
}

# Candidate .env files, one per line: <profile>/.env, then the legacy
# $HOME/.claude/.env when it is a different path. Existence is the caller's check.
ccxp_env_files() {
  printf '%s\n' "$CCXP_PROFILE_DIR/.env"
  local legacy="${HOME:-}/.claude/.env" # profile-dir-ok
  [ "$legacy" = "$CCXP_PROFILE_DIR/.env" ] || printf '%s\n' "$legacy"
}

# First existing candidate from ccxp_env_files; prints nothing and returns 1 when
# none exists. For the machine-global .env loaders.
ccxp_first_env_file() {
  local f
  while IFS= read -r f; do
    [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
  done < <(ccxp_env_files)
  return 1
}

# ccxp_env_value <file> <KEY>: what a dotenv line gives KEY, read as data and never run (a
# repo's .env is not ours to execute). The last such line wins; returns 1 when there is none.
# $HOME, ${HOME} and a leading ~/ are filled in, except inside single quotes.
ccxp_env_value() {
  local line value="" found=1 re="^[[:space:]]*(export[[:space:]]+)?$2=(.*)$"
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    [[ $line =~ $re ]] || continue
    value="${BASH_REMATCH[2]}" found=0
    case "$value" in
      \'*) value="${value#\'}"; value="${value%%\'*}"; continue ;;
      \"*) value="${value#\"}"; value="${value%%\"*}" ;;
      *) value="${value%%[[:space:]]#*}"; value="${value%"${value##*[![:space:]]}"}" ;;
    esac
    value="${value//'${HOME}'/${HOME:-}}"
    value="${value//'$HOME'/${HOME:-}}"
    # shellcheck disable=SC2088  # the two characters as written in the file
    case "$value" in "~/"*) value="${HOME:-}/${value#??}" ;; esac
  done <"$1"
  [ "$found" -eq 0 ] && printf '%s' "$value"
  return "$found"
}

# ccxp_adopt_legacy_state <rel-path> <dest-file>
# One-time carry-over for identity-bearing state (claimant secret, machine id,
# session id) that earlier versions kept under the legacy ~/.claude/state even
# for a named profile: when <dest-file> is missing and the legacy copy
# <home>/.claude/<rel-path> exists and differs, copy it (mode 600) so claims
# made under the old identity are still recognised as ours. Silent no-op else.
ccxp_adopt_legacy_state() {
  local rel="$1" dest="$2" legacy="${HOME:-}/.claude/$1" # profile-dir-ok
  [ -e "$dest" ] && return 0
  [ -r "$legacy" ] && [ "$legacy" != "$dest" ] || return 0
  mkdir -p "$(dirname "$dest")" 2>/dev/null || return 0
  ( umask 077; cp "$legacy" "$dest" ) 2>/dev/null || true
  return 0
}
