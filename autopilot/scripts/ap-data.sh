#!/usr/bin/env bash
# autopilot/scripts/ap-data.sh — where the autopilot's data lives (T20261214-220182; d100000034). Sourceable, no side effects at
# source time, no `set`, bash 3.2 safe. The data is keyed by the repo, not by a clone:
#
#   <profile>/ccxp-autopilot/<owner>--<repo>/{state.json,config.json,history.jsonl}   (dir 700 when created here, files 600)
#
# so two clones of one repo share one run, and a run writes nothing inside any clone. No origin remote: the key is
# local-<folder>-<8 hex of the path>. The profile dir is CCXP_PROFILE_DIR (_session/profile-dir.sh), never a literal ~/.claude.
#
#   ap-slug <repo-root>        owner/repo from origin, else local-<folder>-<hash>
#   ap-data-key <slug>         the directory name: lower case, "/" becomes "--", anything outside [a-z0-9._-] becomes "_"
#   ap-data-dir <repo-root>    the data directory (AUTOPILOT_DATA_DIR overrides, for tests); nothing is created
#   ap-data-dir-slug <slug>    the same directory from a stored slug (a bound repo whose folder is gone)
#   ap-mkdir <dir>             mkdir -p with mode 700 (an existing directory is left as it is)
# Per-file overrides (AUTOPILOT_STATE_FILE, AUTOPILOT_CONFIG_FILE, AUTOPILOT_HISTORY_FILE) stay in autopilot-state.sh.

_AP_DATA_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
# (an already-set CCXP_PROFILE_DIR, e.g. from a test or the HUD, is kept)
[ -n "${CCXP_PROFILE_DIR:-}" ] || { [ -r "$_AP_DATA_HERE/../../_session/profile-dir.sh" ] && . "$_AP_DATA_HERE/../../_session/profile-dir.sh"; }

ap-slug() {
  local root="$1" u slug
  u=$(git -C "$root" remote get-url origin 2>/dev/null || true); u="${u%.git}"; u="${u%/}"
  # the path after the host, subgroups kept (scp form host:path, ssh:// and https:// forms); the host is not part of it, so an
  # ssh alias (github-work) and github.com name the same repo
  slug=""
  if [ -n "$u" ]; then
    case "$u" in
      *://*) slug="${u#*://}"; slug="${slug#*/}" ;;
      *:*) slug="${u#*:}" ;;
      *) slug="" ;;
    esac
    slug="${slug#/}"
    case "$slug" in */*) ;; *) slug="" ;; esac
  fi
  if [ -z "$slug" ]; then
    # the physical path, so /var and /private/var (or a symlinked workspace) name the same folder
    root=$(cd -P "$root" 2>/dev/null && pwd -P || printf '%s' "$root")
    slug="local-$(basename "$root")-$(printf '%s' "$root" | cksum | awk '{printf "%08x", $1}')"
  fi
  printf '%s' "$slug"
}

ap-data-key() {
  local k="${1//\//--}"
  k=$(printf '%s' "$k" | LC_ALL=C sed 's/[^A-Za-z0-9._-]/_/g' | tr '[:upper:]' '[:lower:]')
  case "$k" in .*) k="_${k#.}" ;; esac
  printf '%s' "$k"
}

ap-data-dir() {
  local root="${1:-}"
  if [ -n "${AUTOPILOT_DATA_DIR:-}" ]; then printf '%s' "${AUTOPILOT_DATA_DIR%/}"; return 0; fi
  [ -n "${CCXP_PROFILE_DIR:-}" ] && [ -n "$root" ] || return 1
  printf '%s/ccxp-autopilot/%s' "${CCXP_PROFILE_DIR%/}" "$(ap-data-key "$(ap-slug "$root")")"
}

# ap-data-dir-slug <slug>: the same directory from a stored slug (the session binding), for a repo folder that is gone
ap-data-dir-slug() {
  [ -n "${AUTOPILOT_DATA_DIR:-}" ] && { printf '%s' "${AUTOPILOT_DATA_DIR%/}"; return 0; }
  [ -n "${CCXP_PROFILE_DIR:-}" ] && [ -n "${1:-}" ] || return 1
  printf '%s/ccxp-autopilot/%s' "${CCXP_PROFILE_DIR%/}" "$(ap-data-key "$1")"
}

ap-mkdir() { [ -d "$1" ] || ( umask 077; mkdir -p "$1" ); return 0; }
