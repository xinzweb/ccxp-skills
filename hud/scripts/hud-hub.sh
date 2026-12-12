#!/usr/bin/env bash
# Hub cell data for the ccxp-hud band (T20261212-219007, sub-task 2 of 2 of T20261210-433758).
#
#   hud-hub-json <repo-root>
#
# Prints ONE line: `null` (no hub configured, nothing cached yet, anything unusable) or
#   {"hub":"<repo name>","open":N,"pins":N,"top":null|{"repo","id","title"}}
# open = open tasks across the hub's members, pins = pins that name an open task, top = the first of those
# (todo-hub.sh --json ranking: pins first in pin order). The summary is read from a CACHE; the render path never
# runs todo-hub.sh. A stale or missing cache starts a DETACHED refresh (stamped before the attempt, so a slow or
# failing pass is not retried every poll), like hud-queue-hwm.sh. The first render after a fresh start has no data
# yet and draws no cell; the next one does.
#
# Hub identity, first hit wins (the same order as pin/scripts/pin.sh): env CCXP_HUB_REPO, `git config ccxp.hubRepo`
# of the repo, else the repo itself when its origin/<default> carries dev/HUB.md. None: `null`, no file written.
# Hub clone for the refresh: the repo itself when it is the hub, else the registry entry for the slug
# (todo-hub.sh's hub-resolve-member; `/repo scan` registers it). No clone: nothing cached, cell absent.
#
# State dir: $HUD_HUB_STATE_DIR, else <profile>/state/hud-hub. Test hooks: HUD_HUB_SYNC=1 (refresh in the
# foreground), HUD_HUB_TTL (seconds, default 300), HUD_HUB_TIMEOUT (default 40), HUD_HUB_MAX_AGE (default 3600: an older cache is not shown).
# Read-only for the repos; the only writes are the cache and stamp under the state dir. Silent on any failure.

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"
_HH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=hud-lib.sh
. "$_HH_DIR/hud-lib.sh"

HUD_HUB_TTL="${HUD_HUB_TTL:-300}"
HUD_HUB_TIMEOUT="${HUD_HUB_TIMEOUT:-40}"
HUD_HUB_MAX_AGE="${HUD_HUB_MAX_AGE:-3600}" # a cache older than this is not shown (a refresh that keeps failing must not freeze the numbers)
_HH_SLUG_RE='^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'

_hh-dir() {
  if [ -n "${HUD_HUB_STATE_DIR:-}" ]; then printf '%s' "$HUD_HUB_STATE_DIR"
  elif [ -n "${CCXP_PROFILE_DIR:-}" ]; then printf '%s/state/hud-hub' "$CCXP_PROFILE_DIR"; fi
}

# $1 repo root -> the hub slug (owner/repo) and, as a second line, `own` when it is this repo; nothing when none.
_hh-slug() {
  local root="$1" s="${CCXP_HUB_REPO:-}" b
  [ -n "$s" ] || s=$(git -C "$root" config --get ccxp.hubRepo 2>/dev/null) || s=""
  if [ -n "$s" ]; then
    [[ "$s" =~ $_HH_SLUG_RE ]] || return 0
    printf '%s\n' "$s"; return 0
  fi
  b=$(sl-default-branch "$root" 2>/dev/null) || b=""
  [ -n "$b" ] || return 0
  git -C "$root" cat-file -e "refs/remotes/origin/$b:dev/HUB.md" 2>/dev/null || return 0
  s=$(sl-repo-slug "$root")
  [[ "$s" =~ $_HH_SLUG_RE ]] || return 0
  printf '%s\nown\n' "$s"
}

# $1 repo root $2 slug $3 own(0|1) $4 cache file -> (re)build the cache in the foreground. Never fails.
_hh-refresh-run() {
  local root="$1" slug="$2" own="$3" cache="$4" path="" out tmp lc_me
  lc_me=$(sl-repo-slug "$root" | tr '[:upper:]' '[:lower:]')
  if [ "$own" = 1 ] || [ "$lc_me" = "$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]')" ]; then path="$root"
  else
    path=$( ( set +e; . "$_HH_DIR/../../todo/scripts/todo-hub.sh" >/dev/null 2>&1; hub-resolve-member "$slug" "" 2>/dev/null ) ) || path=""
  fi
  [ -n "$path" ] && [ -d "$path" ] || return 0
  out=$(sl-run-timeout "$HUD_HUB_TIMEOUT" bash "$_HH_DIR/../../todo/scripts/todo-hub.sh" --hub "$path" --json 2>/dev/null) || return 0
  tmp="$cache.tmp.$$"
  printf '%s' "$out" | jq -c --arg slug "$slug" '
    ([.tasks[] | select(.pinned)]) as $p
    | {slug: $slug, data: {hub: ($slug | split("/")[1]), open: (.tasks | length), pins: ($p | length),
        top: (if ($p | length) == 0 then null else ($p[0] | {repo, id, title}) end)}}' > "$tmp" 2>/dev/null \
    && [ -s "$tmp" ] && mv -f "$tmp" "$cache" 2>/dev/null
  rm -f "$tmp" 2>/dev/null
  return 0
}

# $1 repo root $2 slug $3 own $4 cache -> start the refresh detached unless one ran within HUD_HUB_TTL.
_hh-refresh() {
  local root="$1" slug="$2" own="$3" cache="$4" stamp now last=0
  stamp="$cache.stamp"; now=$(date +%s)
  if [ -f "$stamp" ]; then
    last=$(stat -c %Y "$stamp" 2>/dev/null || stat -f %m "$stamp" 2>/dev/null) || last=0
    [[ "$last" =~ ^[0-9]+$ ]] || last=0
    [ "$last" -le "$now" ] || last=0
  fi
  [ $((now - last)) -ge "$HUD_HUB_TTL" ] || return 0
  : > "$stamp" 2>/dev/null || return 0
  if [ "${HUD_HUB_SYNC:-}" = 1 ]; then
    _hh-refresh-run "$root" "$slug" "$own" "$cache"
  else
    ( _hh-refresh-run "$root" "$slug" "$own" "$cache" ) </dev/null >/dev/null 2>&1 &
    disown 2>/dev/null || true
  fi
  return 0
}

hud-hub-json() {
  local root="${1:-}" lines slug own=0 dir cache key out
  [ -n "$root" ] || { echo null; return 0; }
  lines=$(_hh-slug "$root") || lines=""
  slug=$(printf '%s\n' "$lines" | sed -n 1p)
  [ -n "$slug" ] || { echo null; return 0; }
  [ "$(printf '%s\n' "$lines" | sed -n 2p)" = own ] && own=1
  dir=$(_hh-dir)
  [ -n "$dir" ] || { echo null; return 0; }
  mkdir -p "$dir" 2>/dev/null || { echo null; return 0; }
  key=$(printf '%s\0%s' "$root" "$slug" | cksum | cut -d' ' -f1)
  cache="$dir/hub-$key.json"
  _hh-refresh "$root" "$slug" "$own" "$cache"
  [ -s "$cache" ] || { echo null; return 0; }
  local mt now; now=$(date +%s)
  mt=$(stat -c %Y "$cache" 2>/dev/null || stat -f %m "$cache" 2>/dev/null) || mt=0
  [[ "$mt" =~ ^[0-9]+$ ]] || mt=0
  if [[ "$HUD_HUB_MAX_AGE" =~ ^[0-9]+$ ]] && [ $((now - mt)) -gt "$HUD_HUB_MAX_AGE" ]; then echo null; return 0; fi
  out=$(jq -c --arg slug "$slug" 'if .slug == $slug and (.data | type) == "object" then .data else null end' "$cache" 2>/dev/null) || out=""
  printf '%s\n' "${out:-null}"
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  hud-hub-json "$@"
fi
