#!/usr/bin/env bash
# active.sh — the active-repo pointer behind `/repo switch` (T20261209-117117).
#
#   active.sh get | set <path> | clear | file | resolve
#
# `/repo switch` never changes the working directory. It writes one absolute
# path to a per-profile state file; backlog and queue lookups (HUD queue cell,
# /task list|next, /task stage|/task top|/task bottom dry runs, the ccxp-agent dispatcher) read
# it and look at that clone with `git -C <path>` / `<path>/dev/TODO` instead of
# the session cwd. Nothing here cd's, checks out, fetches or writes into the
# pointed-at repo; the only write is the pointer file (mode 600, temp + mv).
#
# The switch also sets `active_repo` (the repo folder name; empty on clear) in the session's registry record, nothing else in it.
#
# File: ${CCXP_ACTIVE_REPO_FILE:-<profile dir>/state/ccxp-active-repo}
# (profile dir: _session/profile-dir.sh). No profile dir and no override = no
# pointer: every reader falls back to the cwd repo. Sourceable; bash 3.2 safe.
#
# active-get exit: 0 valid pointer (path on stdout) | 1 none | 3 stale (the
# folder is gone or is no longer a repo with dev/TODO; message on stderr,
# nothing on stdout, so readers fall back to cwd).

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh"

# active-record <name> — mirror the switch into this session's registry record (`active_repo`, T20261212-121402): the HUD chip
# reads it. Best effort and silent: no registry, no resolvable session or no jq changes nothing and never fails a switch.
# Only that one field of the record is written; the anchor, folder and bus address stay as they are.
function active-record() {
  local s; s="$(dirname "${BASH_SOURCE[0]}")/../_session/session.sh"
  [ -r "$s" ] || return 0
  # the registry accepts [A-Za-z0-9._-] only: a folder name with a space or other characters is stored with each such run replaced by "-"
  local n="$1" p="${2:-}"
  n="$(printf '%s' "$n" | LC_ALL=C tr -c 'A-Za-z0-9._\n-' '-' | cut -c1-80)"
  # the clone's absolute path goes with the name (active_repo_path, T20261214-213302); a clear stores neither
  if [ -n "$n" ] && [ -n "$p" ]; then bash "$s" active-repo "$n" "$p" >/dev/null 2>&1 || true
  else bash "$s" active-repo "$n" >/dev/null 2>&1 || true; fi
}

# active-sanitize <folder-name> — the name as the session record stores it (same rule as active-record).
function active-sanitize() { printf '%s' "$1" | LC_ALL=C tr -c 'A-Za-z0-9._\n-' '-' | cut -c1-80; }

# active-resolve — the repo this SESSION acts on (T20261214-213302; d100000031): `/autopilot on` binds it, `/task` and `/drive`
# follow it. Record first, never the profile pointer file (another session's switch must not move this one):
#   1. the session record's active_repo_path, when it is still a repo with dev/TODO
#   2. else its active_repo folder name, matched EXACTLY (after the record's own sanitising) against the registry
#      (CLAUDE_CONFIG_DIR/ccxp-repos.json); several or no match is a reason, never a guess
#   3. else the cwd repo (no record, no registry, no jq all land here)
# Prints the absolute path; a reason for a stored name that could not be used goes to stderr. Exit 1 only when there is no
# cwd repo either. Sourced callers set CCXP_ACTIVE_SESSION_OFF=1 to skip the record (tests of unrelated code).
function active-resolve() {
  local s name p reg hits n top
  s="$(dirname "${BASH_SOURCE[0]}")/../_session/session.sh"
  if [ -z "${CCXP_ACTIVE_SESSION_OFF:-}" ] && [ -r "$s" ] && command -v jq >/dev/null 2>&1; then
    p="$(bash "$s" active-repo --path 2>/dev/null || true)"
    if [ -n "$p" ] && [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ]; then printf '%s\n' "$p"; return 0; fi
    name="$(bash "$s" active-repo 2>/dev/null || true)"
    if [ -n "$name" ]; then
      reg="${CCXP_PROFILE_DIR:-}/ccxp-repos.json"
      hits=""
      if [ -n "${CCXP_PROFILE_DIR:-}" ] && [ -f "$reg" ]; then
        while IFS= read -r p; do
          [ -n "$p" ] || continue
          [ "$(active-sanitize "$(basename "$p")")" = "$name" ] && [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ] && hits="$hits$p"$'\n'
        done < <(jq -r '.repos[]?.path' "$reg" 2>/dev/null)
      fi
      n="$(printf '%s' "$hits" | grep -c . || true)"
      if [ "$n" = 1 ]; then printf '%s' "$hits" | head -1; return 0; fi
      if [ "$n" = 0 ]; then printf 'repo: the active repo "%s" is not a registered repo with dev/TODO any more; using the cwd repo\n' "$name" >&2
      else printf 'repo: the active repo name "%s" matches %s registered repos; using the cwd repo\n' "$name" "$n" >&2; fi
    fi
  fi
  top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || return 1
  printf '%s\n' "$top"
}

function active-file() {
  if [ -n "${CCXP_ACTIVE_REPO_FILE:-}" ]; then printf '%s\n' "$CCXP_ACTIVE_REPO_FILE"; return 0; fi
  [ -n "${CCXP_PROFILE_DIR:-}" ] || return 1
  printf '%s/state/ccxp-active-repo\n' "$CCXP_PROFILE_DIR"
}

function active-get() {
  local f p
  f="$(active-file)" || return 1
  [ -f "$f" ] || return 1
  IFS= read -r p <"$f" || true
  [ -n "$p" ] || return 1
  if [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ]; then printf '%s\n' "$p"; return 0; fi
  printf 'repo: the active repo pointer is stale (%s); ignoring it, run /repo switch\n' "$p" >&2
  return 3
}

# active-set <path> — path must be a git repo with dev/TODO/; stored physical.
function active-set() {
  local want="${1:-}" abs f dir tmp
  [ -n "$want" ] || { printf 'repo: active-set needs a path\n' >&2; return 2; }
  abs="$(CDPATH='' cd -P -- "$want" 2>/dev/null && pwd -P)" || { printf 'repo: not a folder: %s\n' "$want" >&2; return 4; }
  if [ ! -d "$abs/dev/TODO" ] || [ ! -e "$abs/.git" ]; then
    printf 'repo: %s is not a repo with dev/TODO/\n' "$abs" >&2
    return 5
  fi
  f="$(active-file)" || { printf 'repo: no profile dir; cannot store the active repo\n' >&2; return 6; }
  dir="${f%/*}"
  mkdir -p "$dir" || return 6
  tmp="$(umask 077 && mktemp "$dir/.active-repo.XXXXXX")" || return 6
  printf '%s\n' "$abs" >"$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$f" || return $?
  active-record "${abs##*/}" "$abs"
}

function active-clear() {
  local f
  f="$(active-file)" || { active-record ""; return 0; }
  [ -e "$f" ] && rm -f "$f"
  active-record ""
}

# active-differs-from-cwd <path> — 0 when <path> is not the git toplevel of $PWD.
function active-differs-from-cwd() {
  local top
  top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  top="$(CDPATH='' cd -P -- "$top" 2>/dev/null && pwd -P)" || top=""
  [ "$top" != "$1" ]
}

# active-queue-dir — what a backlog reader uses as its repo root: the valid
# pointer when it names a repo other than the cwd's, else ".". Never fails.
function active-queue-dir() {
  local p
  p="$(active-get 2>/dev/null)" || { printf '.\n'; return 0; }
  if active-differs-from-cwd "$p"; then printf '%s\n' "$p"; else printf '.\n'; fi
}

function active-main() {
  case "${1:-}" in
    get) shift; active-get "$@" ;;
    set) shift; active-set "$@" ;;
    clear) active-clear ;;
    file) active-file ;;
    resolve) active-resolve ;;
    *) printf 'usage: active.sh get | set <path> | clear | file | resolve\n' >&2; return 2 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -euo pipefail
  active-main "$@"
fi
