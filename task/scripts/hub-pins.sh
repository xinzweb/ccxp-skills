#!/usr/bin/env bash
# hub-pins.sh — the hub pins that name one member repo (T20261210-270381, hub phase 3).
#
#   hub-pins.sh <hub-clone> <member-root>
#
# Prints the task ids pinned for <member-root>'s repo, one per line, in pin order, read from the
# hub clone's `origin/<default>` dev/HUB.md (`git show`: no fetch, no network, no working tree).
# Fail open: prints nothing and exits 0 when the hub is not a git repo, has no origin ref or no
# dev/HUB.md, the member has no origin url, or the member repo is not listed under `## Members`
# (d236: a non-member ignores the hub). Whether a pinned task is open, ungated, unclaimed or held
# is the caller's check (autopilot-state.sh top). bash 3.2 safe; sourceable.
set -euo pipefail

HUBPINS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./todo-hub.sh
source "$HUBPINS_DIR/todo-hub.sh"

# hub-pins-slug <member-root> — owner/repo from the member's origin url (lowercase), or nothing.
function hub-pins-slug() {
  local url
  url="$(hub-git "$1" remote get-url origin 2>/dev/null || true)"
  url="${url%.git}"; url="${url%/}"
  [[ "$url" =~ ([^/:]+)/([^/:]+)$ ]] || return 0
  printf '%s/%s\n' "$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')" \
    "$(printf '%s' "${BASH_REMATCH[2]}" | tr '[:upper:]' '[:lower:]')"
}

function hub-pins-main() {
  local hub="${1:-}" member="${2:-}" ref slug tmp
  [ -n "$hub" ] && [ -n "$member" ] || { printf 'usage: hub-pins.sh <hub-clone> <member-root>\n' >&2; return 2; }
  [ -d "$hub" ] && [ -d "$member" ] || return 0
  hub-git "$hub" rev-parse --git-dir >/dev/null 2>&1 || return 0
  ref="$(hub-default-ref "$hub")" || return 0
  slug="$(hub-pins-slug "$member")"
  [ -n "$slug" ] || return 0
  tmp="$(mktemp "${TMPDIR:-/tmp}/hub-pins.XXXXXX")"
  # shellcheck disable=SC2064
  trap "rm -f '$tmp'" EXIT
  hub-git "$hub" show "$ref:dev/HUB.md" >"$tmp" 2>/dev/null || return 0
  hub-parse "$tmp" | LC_ALL=C awk -F'\t' -v me="$slug" '
    function lc(s) { return tolower(s) }
    $1 == "M" { if (lc($2) == me) member = 1 }
    $1 == "P" { n++; tok[n] = lc($2); id[n] = $3 }
    END {
      if (!member) exit 0
      split(me, parts, "/")
      for (i = 1; i <= n; i++) if (tok[i] == me || tok[i] == parts[2]) print id[i]
    }'
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  hub-pins-main "$@"
fi
