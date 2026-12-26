#!/usr/bin/env bash
# idle-wake.sh [plan [--wake] [--alerts] | status]
#
# Token-free, network-free state for the ccxp-agent persona's "Idle wake" (T20261120-105513, n362; T20261226-181125):
# with autopilot off and a session open, CI, routines, usage mode, bus notes (and Slack alerts) are checked without the
# owner. This script owns the "what to start now" decision and the opt-outs, so the persona prose only calls it.
#
#   plan     prints what to do now and exits 0, else prints nothing and exits 1 (disabled, autopilot on, or already
#            running/pending). A state failure exits 3 with a message on stderr.
#              watch <command>    (default) run <command> as one background Bash command: idle-watch.sh checks without a
#                                 model and ends only with a finding. Nothing is printed while this session's watcher
#                                 lives. --alerts (the session can read Slack) is passed on to it.
#              schedule <seconds> (the old way) call ScheduleWakeup once; the next wake time is recorded. A recorded wake
#                                 counts as pending until it is due plus a 2-minute grace.
#            `plan --wake` is for the turn that handles a wake (the watcher ended, or `[idle-wake]` fired): in the old way
#            it ignores the pending record. It also runs the cross-account bus fallback (T20261123-212153): it asks
#            `_bus/bus.sh deliver` for unread notes and prints them, wrapped and labeled as another agent's words, on
#            STDERR (stdout stays the plan line). Silent when the bus is not configured, nothing is unread, or it fails.
#   status   one line: "enabled|disabled <reason>", the watcher (or the recorded next wake epoch, 0 = none).
#
# Opt-out: CCXP_IDLE_WAKE=0, or {"enabled": false} in ${CCXP_IDLE_DIR:-<profile dir>/ccxp-idle}/config.json.
# Old way instead of the watcher: CCXP_IDLE_WATCH=0, or {"watch": false} in that file.
# Interval: {"minutes": N} in that file or CCXP_IDLE_MINUTES (default 30, never below 5: the alerts check's own
# 5-minute rate limit). Autopilot state: `autopilot-state.sh status` of the repo this session is bound to
# (else its active repo, else the working directory's); autopilot wakes
# already carry the checks, so autopilot on means no idle wake.
# State: ${CCXP_IDLE_DIR:-<profile dir>/ccxp-idle}/next-at, or .../<session label>/ when the session registry knows this
# session (T20261211-336874: a wake belongs to one session); watch-<Claude Code pid>.lock in the folder itself.
# Test hooks: CCXP_IDLE_NOW (epoch seconds), CCXP_SESSION_PID (the Claude Code process).
set -euo pipefail

_IW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -r "$_IW_DIR/../../_session/profile-dir.sh" ] && . "$_IW_DIR/../../_session/profile-dir.sh"

function iw-now() { echo "${CCXP_IDLE_NOW:-$(date +%s)}"; }

function iw-dir() {
  if [ -n "${CCXP_IDLE_DIR:-}" ]; then echo "$CCXP_IDLE_DIR"; return 0; fi
  [ -n "${CCXP_PROFILE_DIR:-}" ] || return 1
  echo "$CCXP_PROFILE_DIR/ccxp-idle"
}

# Prints "" when enabled, else the reason.
function iw-disabled() {
  local dir; dir="$(iw-dir 2>/dev/null || true)"
  [ "${CCXP_IDLE_WAKE:-1}" != 0 ] || { echo "CCXP_IDLE_WAKE=0"; return 0; }
  if [ -n "$dir" ] && [ -r "$dir/config.json" ] && [ "$(jq -r '.enabled == false' "$dir/config.json" 2>/dev/null || echo false)" = true ]; then
    echo "config.json enabled=false"; return 0
  fi
  return 0
}

function iw-minutes() {
  local dir m="${CCXP_IDLE_MINUTES:-}"; dir="$(iw-dir 2>/dev/null || true)"
  if ! [[ "$m" =~ ^[0-9]{1,4}$ ]] && [ -n "$dir" ] && [ -r "$dir/config.json" ]; then
    m="$(jq -r '(.minutes // empty) | numbers | floor' "$dir/config.json" 2>/dev/null || true)"
  fi
  [[ "$m" =~ ^[0-9]{1,4}$ ]] || m=30
  m=$((10#$m)); [ "$m" -ge 5 ] || m=5
  echo "$m"
}

# true unless the old way was asked for
function iw-watching() {
  local dir; dir="$(iw-dir 2>/dev/null || true)"
  [ "${CCXP_IDLE_WATCH:-1}" != 0 ] || return 1
  [ -z "$dir" ] || [ ! -r "$dir/config.json" ] || [ "$(jq -r '.watch == false' "$dir/config.json" 2>/dev/null || echo false)" != true ]
}

# The Claude Code process this shell runs under (the one a background command reports to), or nothing.
function iw-owner-pid() { bash -c '. "$1" && session_claude_pid' _ "$_IW_DIR/../../_session/session.sh" 2>/dev/null || true; }

function iw-pid-start() { [ -n "${1:-}" ] && TZ=UTC LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | sed -e 's/^ *//' -e 's/ *$//' -e 's/  */ /g' || true; }

# alive, and still the process that was recorded (not a reused pid)
function iw-pid-live() {
  [[ "${1:-}" =~ ^[0-9]+$ ]] && kill -0 "$1" 2>/dev/null && { [ -z "${2:-}" ] || [ "$(iw-pid-start "$1")" = "$2" ]; }
}

# The lock is one line, tab separated: pid, its start, owner pid, owner start, last check epoch ("-" = unknown). It is
# keyed by the Claude Code process: sessions that share a state folder, and a renamed anchor, never take each other's
# watcher. With no such process found, one watch.lock beside next-at.
# iw-lock-file [owner pid]
function iw-lock-file() {
  local owner d nf
  if [ $# -gt 0 ]; then owner="$1"; else owner="$(iw-owner-pid)"; fi
  if [ -n "$owner" ]; then d="$(iw-dir)" || return 1; echo "$d/watch-$owner.lock"; return 0; fi
  nf="$(iw-next-file)" || return 1; echo "$(dirname "$nf")/watch.lock"
}
# iw-lock-field <n> <lock file>
function iw-lock-field() { local f="${2:?}"; cut -f"$1" "$f" 2>/dev/null | sed 's/^-$//' || true; }
# iw-lock-write <lock file> <pid> <start> <owner> <owner start> <last check>
function iw-lock-write() {
  local f="$1"; shift
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "${2:--}" "${3:--}" "${4:--}" "${5:--}" >"$f.tmp.$$" && mv -f "$f.tmp.$$" "$f"
}

# This Claude Code process has a watcher that lives.
function iw-watcher-live() {
  local f; f="$(iw-lock-file)" || return 1
  iw-pid-live "$(iw-lock-field 1 "$f")" "$(iw-lock-field 2 "$f")" || return 1
  [ -z "$(iw-lock-field 3 "$f")" ] || iw-pid-live "$(iw-lock-field 3 "$f")" "$(iw-lock-field 4 "$f")"
}

function iw-autopilot-on() {
  [ "$(bash "$_IW_DIR/../../autopilot/scripts/autopilot-state.sh" status 2>/dev/null || echo off)" = on ]
}

# The file of the recorded wake: per session label when the registry resolves this session, else the profile-wide one.
function iw-next-file() {
  local dir label sf; dir="$(iw-dir)" || return 1
  # Isolation on (T20261212-303878): the wake record lives in this session's slot (<slot>/idle/next-at); CCXP_IDLE_DIR still wins.
  if [ -z "${CCXP_IDLE_DIR:-}" ] && sf="$(ccxp_slot_file idle/next-at)"; then echo "$sf"; return 0; fi
  label="$(bash "$_IW_DIR/../../_session/session.sh" whoami --field label 2>/dev/null | tr -c 'A-Za-z0-9._\n-' '_' | head -n1)" || label=""
  label="${label#.}"
  if [ -n "$label" ]; then echo "$dir/$label/next-at"; else echo "$dir/next-at"; fi
}

function iw-next() {
  local nf v=0; nf="$(iw-next-file 2>/dev/null)" || { echo 0; return 0; }
  [ -r "$nf" ] && v="$(head -c 20 "$nf" 2>/dev/null | tr -d '[:space:]')" || true
  [[ "$v" =~ ^[0-9]{1,12}$ ]] || v=0
  echo "$((10#$v))"
}

# The bus fallback of `plan --wake`: unread notes of this profile, wrapped, on stderr. Never fails the plan.
function iw-bus-notes() {
  local bus="$_IW_DIR/../../_bus/bus.sh" out
  [ -r "$bus" ] || return 0
  out="$(bash "$bus" deliver --event IdleWake </dev/null 2>/dev/null)" || return 0
  [ -n "$out" ] || return 0
  jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$out" >&2 2>/dev/null || true
  # delivered: the watcher counts unread notes from zero again
  local nf; if nf="$(iw-next-file 2>/dev/null)"; then rm -f "$(dirname "$nf")/watch-bus" 2>/dev/null || true; fi
  return 0
}

function iw-plan() {
  local dir nf now next gap why wake=0 alerts=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --wake) wake=1 ;;
      --alerts) alerts=" --alerts" ;;
      *) echo "idle-wake: unknown argument $1" >&2; return 2 ;;
    esac
    shift
  done
  why="$(iw-disabled)"
  [ -z "$why" ] || return 1
  iw-autopilot-on && return 1
  # After the gates: a note is marked delivered once printed, so it is only printed when the wake chain is on.
  [ "$wake" = 0 ] || iw-bus-notes
  dir="$(iw-dir)" || { echo "idle-wake: no profile dir; set CCXP_IDLE_DIR" >&2; return 3; }
  if iw-watching; then
    nf="$(iw-next-file)"
    { mkdir -p "$(dirname "$nf")" && [ -w "$(dirname "$nf")" ]; } || { echo "idle-wake: cannot write $dir" >&2; return 3; }
    iw-watcher-live && return 1
    echo "watch bash $(printf '%q' "$_IW_DIR/idle-watch.sh") run$alerts"
    return 0
  fi
  now="$(iw-now)"; next="$(iw-next)"
  # Pending: a wake is recorded and not yet more than 2 minutes past due.
  if [ "$wake" = 0 ] && [ "$next" -gt 0 ] && [ "$now" -le $((next + 120)) ]; then return 1; fi
  gap=$(( $(iw-minutes) * 60 ))
  nf="$(iw-next-file)"
  { mkdir -p "$(dirname "$nf")" && echo $((now + gap)) >"$nf"; } || { echo "idle-wake: cannot write $dir" >&2; return 3; }
  echo "schedule $gap"
}

function iw-status() {
  local why; why="$(iw-disabled)"
  if [ -n "$why" ]; then echo "disabled $why next=$(iw-next)"; return 0; fi
  if iw-autopilot-on; then echo "disabled autopilot on next=$(iw-next)"; return 0; fi
  if iw-watching; then
    if iw-watcher-live; then local f; f="$(iw-lock-file)"; echo "enabled minutes=$(iw-minutes) watcher=$(iw-lock-field 1 "$f") last-check=$(iw-lock-field 5 "$f")"
    else echo "enabled minutes=$(iw-minutes) watcher=none"; fi
    return 0
  fi
  echo "enabled minutes=$(iw-minutes) next=$(iw-next)"
}

function idle-wake() {
  case "${1:-}" in
    plan) shift; iw-plan "$@" ;;
    status) iw-status ;;
    *) echo "usage: idle-wake.sh plan [--wake] [--alerts] | status" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  idle-wake "$@"
fi
