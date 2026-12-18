#!/usr/bin/env bash
# dop-gate.sh: the degree-of-parallelism limit of the throttling mode (T20261217-295622, d258). Read-only; no writes but usage-mode.sh's own state.
#   dop-gate.sh check [--job N]   exit 0 = the launch may go ahead; exit 10 = refused, the message is on stdout
#   dop-gate.sh limit             the limit of the current mode: unlimited | 2 | 1
# Limits: GREEN none, AMBER 2 jobs at a time, RED 1. Running jobs = the running rows of this session's ledger (ledger.sh file), without the
# autopilot-flagged ones (the autopilot has its own max_dop), without `(reserved)` rows (a number taken by `job next` and not started, possibly abandoned)
# and without row N (the job being launched has its row already: `job next`).
# Fails OPEN (exit 0, silent): mode not computable, no ledger, no jq. Messages: "AMBER: 2 jobs at a time, queued", "RED: one job at a time, queued".
set -euo pipefail

_DG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

function dg-limit-of() { case "$1" in RED) echo 1 ;; AMBER) echo 2 ;; *) echo unlimited ;; esac; }

function dg-mode() { bash "$_DG_DIR/usage-mode.sh" --no-write 2>/dev/null | head -1; }

function dg-running() {
  local skip="${1:-}" f
  f=$(bash "$_DG_DIR/../../hud/scripts/ledger.sh" file 2>/dev/null) || return 1
  [ -r "$f" ] || { echo 0; return 0; }
  jq -r --arg skip "$skip" '[(.running // [])[] | select((.flags // "" | split(",") | index("autopilot")) == null) | select((.title // "") != "(reserved)") | select(($skip == "") or ((.job | tostring) != $skip))] | length' "$f" 2>/dev/null
}

function dop-gate() {
  local cmd="${1:-}" job="" mode limit running
  [ $# -eq 0 ] || shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --job) [ $# -ge 2 ] || { echo "usage: dop-gate.sh check [--job N] | limit" >&2; return 64; }; job="${2#[jr]}"; shift 2 ;;
      *) echo "usage: dop-gate.sh check [--job N] | limit" >&2; return 64 ;;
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
      running=$(dg-running "$job") || return 0
      [[ "$running" =~ ^[0-9]+$ ]] || return 0
      if [ "$running" -ge "$limit" ]; then
        if [ "$limit" = 1 ]; then echo "RED: one job at a time, queued"; else echo "AMBER: 2 jobs at a time, queued"; fi
        return 10
      fi
      ;;
    *) echo "usage: dop-gate.sh check [--job N] | limit" >&2; return 64 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dop-gate "$@"
fi
