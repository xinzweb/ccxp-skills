#!/usr/bin/env bash
# hud-plan.sh: the name of the Claude plan this profile is logged in with, as Claude Code keeps it in the profile's
# .claude.json (oauthAccount.planDisplayName, for example "Ultra"). The ONE reader of that file for the HUD and the
# usage mode (T20270101-343739): nothing else of the account is read into output or cache. Read-only toward the profile.
#
#   hud-plan.sh        prints the plan name; nothing when there is no file, no such field or it is no plain name. Exit 0.
#
# The file can be large and the HUD asks often, so the answer is kept in <hud cache dir>/plan-name with the file's
# change time and size, and the file is parsed again only when one of them moved.
set -uo pipefail

_HP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=hud-rate-cache.sh
. "$_HP_DIR/hud-rate-cache.sh"

# The account file of the profile: inside CLAUDE_CONFIG_DIR, and in $HOME itself for the default profile.
_hp-account-file() {
  local dir="${CLAUDE_CONFIG_DIR:-}"
  if [ -z "$dir" ]; then
    dir="${CCXP_PROFILE_DIR:-}"
    if [ "$dir" = "${HOME:-}/.claude" ]; then dir="${HOME:-}"; fi # profile-dir-ok
  fi
  [ -n "$dir" ] || return 1
  printf '%s/.claude.json' "${dir%/}"
}

# _hp-stamp FILE: change time and size (GNU stat, else BSD stat)
_hp-stamp() { stat -L -c '%Y %s' "$1" 2>/dev/null || stat -L -f '%m %z' "$1" 2>/dev/null; }

# _hp-remember CACHE KEY NAME: best effort, atomic, mode 600
_hp-remember() {
  (
    umask 077
    mkdir -p "$(dirname "$1")" 2>/dev/null || exit 0
    printf '%s\n%s\n' "$2" "$3" >"$1.tmp.$$" 2>/dev/null && mv -f "$1.tmp.$$" "$1" 2>/dev/null || command rm -f "$1.tmp.$$" 2>/dev/null
  ) 2>/dev/null || true
}

hud-plan-name() {
  local file stamp key cache="" dir seen="" name=""
  file=$(_hp-account-file) || return 0
  [ -f "$file" ] && [ -r "$file" ] || return 0
  stamp=$(_hp-stamp "$file") || return 0
  key="$stamp $file"
  if dir=$(_hrc-dir); then cache="$dir/plan-name"; fi
  if [ -n "$cache" ] && [ -r "$cache" ]; then
    { IFS= read -r seen; IFS= read -r name; } <"$cache" || true
    if [ "$seen" = "$key" ]; then
      [ -z "$name" ] || printf '%s\n' "$name"
      return 0
    fi
  fi
  # Only this one field leaves the file; a value that is no short plain name counts as none.
  name=$(jq -r '.oauthAccount? | objects | .planDisplayName | strings | select(test("\\A[A-Za-z0-9 ._+-]{1,40}\\z"))' "$file" 2>/dev/null) || return 0
  [ -z "$cache" ] || _hp-remember "$cache" "$key" "$name"
  [ -z "$name" ] || printf '%s\n' "$name"
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  hud-plan-name
fi
