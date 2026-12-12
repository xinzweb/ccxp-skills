#!/usr/bin/env bash
# rulebook-pending.sh: the "rule book export pending" marker (T20261211-419206, slice 2 of T20261112-143063).
#   rulebook-pending.sh mark|status|surface|export|clear [--decisions <file>]
# The marker is a file beside the decisions log (<log>.rulebook-pending). `ledger.sh decision add|supersede|retire` calls `mark`.
# With no rule book configured (rulebook-path.sh prints nothing) mark, status and surface do nothing: no file, no output.
#   mark     write the marker (only when a rule book is configured)
#   status   exit 0 and print "pending" when marked and configured, else exit 1
#   surface  print the reminder text once per marker change (hooks use this); silent otherwise
#   export   render the rule book to the configured path (render-rulebook.sh) and clear the marker on success
#   clear    remove the marker and its surfaced stamp
# Hook-facing commands never fail loudly: mark/status/surface/clear always end exit 0 or 1 as above, never with a stack of noise.
# See agent-pairing/rulebook.md.
set -uo pipefail

function rulebook-pending-here() { cd "$(dirname "${BASH_SOURCE[0]}")" && pwd; }

function rulebook-pending-decisions() {
  local d="${1:-${CCXP_DECISIONS_FILE:-}}"
  if [ -z "$d" ] && [ -n "${CCXP_LEDGER_FILE:-}" ]; then
    d="$(dirname "$CCXP_LEDGER_FILE")/ccxp-decisions.json"  # same default as ledger.sh decisions-file
  fi
  if [ -z "$d" ]; then
    # shellcheck source=/dev/null
    [ -r "$(rulebook-pending-here)/../../_session/profile-dir.sh" ] && . "$(rulebook-pending-here)/../../_session/profile-dir.sh"
    d="${CCXP_PROFILE_DIR:-}/ccxp-decisions.json"
  fi
  printf '%s' "$d"
}

function rulebook-pending-marker() { local d; d=$(rulebook-pending-decisions "${1:-}"); printf '%s.rulebook-pending' "${d%.json}"; }

# Configured rule book path (empty when unset).
function rulebook-pending-target() { bash "$(rulebook-pending-here)/rulebook-path.sh" 2>/dev/null || true; }

function rulebook-pending-mark() {
  local m tmp; m=$(rulebook-pending-marker "${1:-}")
  [ -n "$(rulebook-pending-target)" ] || return 0
  mkdir -p "$(dirname "$m")" 2>/dev/null || return 0
  tmp="$m.tmp.$$"
  { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$$"; } >"$tmp" 2>/dev/null && mv -f "$tmp" "$m" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  return 0
}

function rulebook-pending-status() {
  local m; m=$(rulebook-pending-marker "${1:-}")
  [ -f "$m" ] && [ -n "$(rulebook-pending-target)" ] || return 1
  echo pending
}

# The surfaced stamp is per session id (T20261211-336874) so one session's reminder does not hide it from the others;
# an unresolved caller keeps the single profile-wide stamp.
function rulebook-pending-stamp-file() {
  local m="$1" sid sf
  # Isolation on (T20261212-303878): the stamp is one file in this session's slot; the marker itself stays profile-wide.
  if ! declare -F ccxp_slot_file >/dev/null 2>&1 && [ -r "$(rulebook-pending-here)/../../_session/profile-dir.sh" ]; then
    local pd="${CCXP_PROFILE_DIR:-}"; . "$(rulebook-pending-here)/../../_session/profile-dir.sh"; [ -z "$pd" ] || CCXP_PROFILE_DIR="$pd"
  fi
  if declare -F ccxp_slot_file >/dev/null 2>&1 && sf="$(ccxp_slot_file rulebook-stamp)"; then printf '%s' "$sf"; return 0; fi
  sid=$(bash "$(rulebook-pending-here)/../../_session/session.sh" whoami --field session 2>/dev/null | tr -c 'A-Za-z0-9._\n-' '_' | head -n1)
  sid="${sid#.}"
  if [ -n "$sid" ]; then printf '%s.surfaced.%s' "$m" "$sid"; else printf '%s.surfaced' "$m"; fi
}

function rulebook-pending-surface() {
  local m stamp target sf; m=$(rulebook-pending-marker "${1:-}")
  [ -f "$m" ] || return 0
  target=$(rulebook-pending-target)
  [ -n "$target" ] || return 0
  stamp=$(cat "$m" 2>/dev/null) || return 0
  sf=$(rulebook-pending-stamp-file "$m")
  [ "$(cat "$sf" 2>/dev/null)" != "$stamp" ] || return 0
  mkdir -p "$(dirname "$sf")" 2>/dev/null
  printf '%s\n' "$stamp" >"$sf" 2>/dev/null || return 0
  printf 'Rule book export pending: the decisions log changed since the last export. Dispatch ONE background job to run `bash %q export` (it renders %s and clears this marker), then tell the owner in one line. Do not export again for the same burst of changes.\n' \
    "$(rulebook-pending-here)/rulebook-pending.sh" "$target"
}

function rulebook-pending-export() {
  local dec target before m; dec=$(rulebook-pending-decisions "${1:-}"); target=$(rulebook-pending-target)
  m=$(rulebook-pending-marker "${1:-}"); before=$(cat "$m" 2>/dev/null || true)
  [ -n "$target" ] || { echo "rulebook-pending: no rule book configured" >&2; return 1; }
  mkdir -p "$(dirname "$target")" || return 1
  bash "$(rulebook-pending-here)/render-rulebook.sh" --decisions "$dec" --out "$target" || return 1
  # Compare-and-clear: a decision written while rendering re-marks, so the marker stays for the next export.
  [ "$(cat "$m" 2>/dev/null || true)" = "$before" ] && rulebook-pending-clear "$dec"
  return 0
}

function rulebook-pending-clear() {
  local m; m=$(rulebook-pending-marker "${1:-}")
  rm -f "$m" "$m.surfaced" "$m".surfaced.* 2>/dev/null
  # slot stamps (isolation on) never equal a new marker's content; removing them keeps the folders tidy
  rm -f "${CCXP_SESSIONS_DIR:-${CCXP_PROFILE_DIR:-/nonexistent}/ccxp-sessions}"/*/rulebook-stamp 2>/dev/null
  return 0
}

function rulebook-pending() {
  local cmd="${1:-}" dec=""; shift || true
  if [ "${1:-}" = "--decisions" ]; then dec="${2:-}"; fi
  case "$cmd" in
    mark) rulebook-pending-mark "$dec" ;;
    status) rulebook-pending-status "$dec" ;;
    surface) rulebook-pending-surface "$dec" ;;
    export) rulebook-pending-export "$dec" ;;
    clear) rulebook-pending-clear "$dec" ;;
    *) echo "usage: rulebook-pending.sh mark|status|surface|export|clear [--decisions <file>]" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  rulebook-pending "$@"
fi
