#!/usr/bin/env bash
# dop-gate.sh: the degree-of-parallelism limit of the throttling mode (T20261217-295622, d258; RED and AMBER amended by d100000201/2, T20261220-399715).
#   dop-gate.sh check [--job N]   exit 0 = the launch may go ahead; exit 10 = refused, the message is on stdout (read-only)
#   dop-gate.sh limit             the effective limit: unlimited | <n> (0 = no new job)  (read-only)
#   dop-gate.sh cap [show | set <n> | clear]   the owner DOP cap (n >= 1), kept in the usage-mode state directory; show prints the number or "none"
# Limits (usage-mode.sh um-dop-of): GREEN none, AMBER 1 job at a time, RED 0: no dispatch of any kind, no override, whatever the running count or
# the owner cap (autopilot-flagged jobs included). Jobs on the local model (local-job.py, local-lane.md) never come here, and no flag or label exempts a dispatch.
# The owner cap (n >= 1) lowers GREEN only, never AMBER or RED (effective = the smaller). Running jobs = the running rows of this session's ledger (ledger.sh file), without the
# autopilot-flagged ones (the autopilot has its own max_dop), without `(reserved)` rows (a number taken by `job next` and not started, possibly abandoned)
# and without row N (the job being launched has its row already: `job next`).
# Fails OPEN (exit 0, silent): mode not computable, no ledger, no jq (RED needs no ledger: it refuses before the ledger is read). Messages: "RED: no new jobs, queued",
# "AMBER: 1 job at a time, queued", "DOP cap <n>: queued".
set -euo pipefail

_DG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The one definition of "running now" (also used by the HUD and ledger.sh): started rows only, `(reserved)` rows never count.
# shellcheck source=/dev/null
. "$_DG_DIR/../../hud/scripts/ledger-running.sh"
# shellcheck source=/dev/null
. "$_DG_DIR/usage-mode.sh"   # um-dop-of: the one mode to DOP table

# The owner cap file sits beside usage-mode.json (the HUD cache dir).
function dg-cap-file() {
  local d
  d=$(bash "$_DG_DIR/../../hud/scripts/hud-rate-cache.sh" path 2>/dev/null) || return 1
  printf '%s/dop-cap' "$(dirname "$d")"
}

# dg-cap -> the owner cap, or empty (none, unreadable or not a positive integer).
function dg-cap() {
  local f v=""
  f=$(dg-cap-file) || return 0
  [ -r "$f" ] && v=$(head -1 "$f" 2>/dev/null | tr -d '[:space:]') || true
  if [[ "$v" =~ ^[1-9][0-9]*$ ]]; then printf '%s' "$v"; fi
  return 0
}

# dg-limit-of MODE -> the effective limit: the mode's DOP, lowered by the owner cap (RED stays 0).
function dg-limit-of() {
  local l cap; l=$(um-dop-of "$1"); cap=$(dg-cap)
  if [ -n "$cap" ] && { [ "$l" = unlimited ] || [ "$cap" -lt "$l" ]; }; then l=$cap; fi
  echo "$l"
}

function dg-cap-cmd() {
  local f; f=$(dg-cap-file) || { echo "dop-gate: no cache directory" >&2; return 1; }
  case "${1:-show}" in
    show) dg-cap | grep . || echo none ;;
    set) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || { echo "usage: dop-gate.sh cap [show | set <n> | clear] (n >= 1)" >&2; return 64; }
         ( umask 077; mkdir -p "$(dirname "$f")" && printf '%s\n' "$2" >"$f" ) && echo "$2" ;;
    clear) command rm -f "$f" 2>/dev/null || true; echo none ;;
    *) echo "usage: dop-gate.sh cap [show | set <n> | clear] (n >= 1)" >&2; return 64 ;;
  esac
}

function dg-mode() { bash "$_DG_DIR/usage-mode.sh" --no-write 2>/dev/null | head -1; }

function dg-running() {
  local skip="${1:-}" f
  f=$(bash "$_DG_DIR/../../hud/scripts/ledger.sh" file 2>/dev/null) || return 1
  lr-gate-count "$f" "$skip"
}

function dop-gate() {
  local cmd="${1:-}" job="" mode limit running
  [ $# -eq 0 ] || shift
  if [ "$cmd" = cap ]; then dg-cap-cmd "$@"; return; fi
  while [ $# -gt 0 ]; do
    case "$1" in
      --job) [ $# -ge 2 ] || { echo "usage: dop-gate.sh check [--job N] | limit | cap [show|set <n>|clear]" >&2; return 64; }; job="${2#[jr]}"; shift 2 ;;
      *) echo "usage: dop-gate.sh check [--job N] | limit | cap [show|set <n>|clear]" >&2; return 64 ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || return 0
  mode=$(dg-mode) || mode=""
  case "$mode" in GREEN | AMBER | RED) ;; *) return 0 ;; esac
  limit=$(dg-limit-of "$mode")
  case "$cmd" in
    limit) echo "$limit" ;;
    check)
      [ "$limit" != unlimited ] || return 0
      if [ "$mode" = RED ]; then echo "RED: no new jobs, queued"; return 10; fi   # DOP 0: the running count is irrelevant
      running=$(dg-running "$job") || return 0
      [[ "$running" =~ ^[0-9]+$ ]] || return 0
      if [ "$running" -ge "$limit" ]; then
        if [ "$limit" = "$(um-dop-of "$mode")" ]; then echo "AMBER: 1 job at a time, queued"; else echo "DOP cap $limit: queued"; fi
        return 10
      fi
      ;;
    *) echo "usage: dop-gate.sh check [--job N] | limit | cap [show|set <n>|clear]" >&2; return 64 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dop-gate "$@"
fi
