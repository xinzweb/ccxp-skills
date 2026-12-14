#!/usr/bin/env bash
# repo-account.sh <repo path>: does the repo resolve to the GitHub account of this session? Same idea as repo-profile.sh,
# for the soft switch gate (/repo switch, T20261214-664125). Read-only, no network.
# Prints one line `<same|other|unknown> <repo's GH_CONFIG_DIR or ->` and exits 0 (exit 2 = usage).
# Each account has its own gh config dir, so the check compares GH_CONFIG_DIR values:
#   target:  the dir a shell started in the repo would have (_repos/gh-config.sh: direnv, else the .envrc chain)
#   session: this session's own GH_CONFIG_DIR, else the same resolution from the session cwd
# `~`, `$HOME` and trailing slashes are normalised; no assignment anywhere is the gh default
# (${XDG_CONFIG_HOME:-$HOME/.config}/gh), which equals another unassigned side. A value that cannot be
# resolved statically ($VAR, command substitution, a relative path) is `unknown`. Different directories
# may still be one login; that is `other` too, deliberately (the safe side).
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../_repos/gh-config.sh"

# ra-normalise <value>: absolute path without trailing slashes, or `unknown`
function ra-normalise() {
  local v="${1:-}"
  v="${v//\$\{HOME\}/$HOME}"; v="${v//\$HOME/$HOME}"
  # shellcheck disable=SC2088 # literal tilde match on purpose
  [[ "$v" == "~" || "$v" == "~/"* ]] && v="$HOME${v#\~}"
  while [[ "$v" == */ && "$v" != "/" ]]; do v="${v%/}"; done
  if [[ -z "$v" || "$v" == *'$'* || "$v" == *'`'* || "$v" == *'('* || "$v" != /* ]]; then printf 'unknown'; else printf '%s' "$v"; fi
}

# ra-resolve <dir>: normalised GH_CONFIG_DIR of a shell started in <dir>, the default when nothing assigns it, or `unknown`
function ra-resolve() {
  local dir="$1" d r
  d="$(gh-config-dir "$dir")"
  if [ -z "$d" ]; then
    r="$(gh-config-envrc-lookup "$dir")"
    [ "$r" != unknown ] || { printf 'unknown'; return 0; }
    printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/gh"
    return 0
  fi
  ra-normalise "$d"
}

function repo-account() {
  local repo="${1:-}" want have
  [ -n "$repo" ] && [ -d "$repo" ] || { echo "usage: repo-account.sh <repo path>" >&2; return 2; }
  repo="$(cd "$repo" && pwd -P)"
  want="$(ra-resolve "$repo")"
  if [ -n "${GH_CONFIG_DIR:-}" ]; then have="$(ra-normalise "$GH_CONFIG_DIR")"; else have="$(ra-resolve "$(pwd -P)")"; fi
  if [ "$want" = unknown ]; then echo "unknown -"; return 0; fi
  if [ "$have" = unknown ]; then echo "unknown $want"; return 0; fi
  if [ "$want" = "$have" ]; then echo "same $want"; else echo "other $want"; fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then repo-account "$@"; fi
