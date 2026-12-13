#!/usr/bin/env bash
# active.sh — the active-repo pointer behind `/repo switch` (T20261209-117117).
#
#   active.sh get | set <path> | clear | file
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
  local n="$1"
  n="$(printf '%s' "$n" | LC_ALL=C tr -c 'A-Za-z0-9._\n-' '-' | cut -c1-80)"
  bash "$s" active-repo "$n" >/dev/null 2>&1 || true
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
  active-record "${abs##*/}"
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
    *) printf 'usage: active.sh get | set <path> | clear | file\n' >&2; return 2 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -euo pipefail
  active-main "$@"
fi
