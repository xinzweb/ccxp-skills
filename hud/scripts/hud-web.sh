#!/usr/bin/env bash
# hud-web.sh: lifecycle of the HUD web dashboard (T20261219-717122): on | off | status | open.
#
#   hud-web.sh on [--port N]   start hud/web/server.py detached (stdin: the mod's JSON context {cwd, session_id, ci, ...});
#                              waits for a health check, prints the URL and pid; already running: says so and refreshes the context
#   hud-web.sh off             stop the server named in our own pid file, after checking that process IS this server
#   hud-web.sh status          running or stopped, URL, pid, uptime
#   hud-web.sh open            print the URL and open it in the default browser (HUD_WEB_OPEN_CMD overrides the opener)
#
# State: <profile dir>/state/ccxp-hud-web/ (pid, port, started, context.json; mode 600; HUD_WEB_STATE_DIR overrides, tests).
# The profile dir honours CLAUDE_CONFIG_DIR (_session/profile-dir.sh). The server listens on 127.0.0.1 only; there is no flag
# or variable to change that. It stops when the Claude Code session named in the context is no longer live (server.py).
# Default port: HUD_WEB_DEFAULT_PORT below (documented in hud/README.md and hud/HELP.md). Sourceable, idempotent.
set -euo pipefail

HUD_WEB_DEFAULT_PORT=47615
_HW_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_HW_SERVER="$(cd "$_HW_HERE/../web" && pwd)/server.py"

function hw-say() { printf 'ccxp-hud web: %s\n' "$*"; }

function hw-state-dir() {
  if [[ -n "${HUD_WEB_STATE_DIR:-}" ]]; then printf '%s' "$HUD_WEB_STATE_DIR"; return 0; fi
  # shellcheck source=../../_session/profile-dir.sh
  . "$_HW_HERE/../../_session/profile-dir.sh"
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  printf '%s/state/ccxp-hud-web' "$CCXP_PROFILE_DIR"
}

# hw-is-ours <pid> <state dir>: the process command line is this server, started for this state dir
function hw-is-ours() {
  local cmd
  cmd="$(ps -o command= -p "$1" 2>/dev/null)" || return 1
  [[ "$cmd" == *"hud/web/server.py"* && ( "$cmd" == *"--state-dir $2" || "$cmd" == *"--state-dir $2 "* ) ]]
}

function hw-pid() { local p; p="$(cat "$1/pid" 2>/dev/null)" || return 1; [[ "$p" =~ ^[0-9]+$ ]] && printf '%s' "$p"; }

function hw-clean() { rm -f "$1/pid" "$1/port" "$1/started"; }

# hw-live <dir>: prints the pid and returns 0 when the pid file names a live process that is this server. A stale pid
# file (dead process, or a live one that is not this server) is cleaned and never signalled.
function hw-live() {
  local dir="$1" pid
  pid="$(hw-pid "$dir")" || { hw-clean "$dir"; return 1; }
  if kill -0 "$pid" 2>/dev/null && hw-is-ours "$pid" "$dir"; then printf '%s' "$pid"; return 0; fi
  hw-clean "$dir"
  return 1
}

function hw-url() { printf 'http://127.0.0.1:%s/' "$(cat "$1/port" 2>/dev/null || printf '%s' "$HUD_WEB_DEFAULT_PORT")"; }

function hw-uptime() {
  local t now s
  t="$(cat "$1/started" 2>/dev/null)" || return 0
  [[ "$t" =~ ^[0-9]+$ ]] || return 0
  now="$(date +%s)"; s=$(( now - t )); (( s < 0 )) && s=0
  if (( s >= 3600 )); then printf '%dh %dm' $(( s / 3600 )) $(( s % 3600 / 60 ))
  elif (( s >= 60 )); then printf '%dm %ds' $(( s / 60 )) $(( s % 60 ))
  else printf '%ds' "$s"; fi
}

function hw-status() {
  local dir pid
  dir="$(hw-state-dir)" || { hw-say "cannot find the profile dir"; return 1; }
  if pid="$(hw-live "$dir")"; then
    hw-say "running $(hw-url "$dir") pid $pid up $(hw-uptime "$dir") (state $dir)"
  else
    hw-say "stopped (state $dir)"
  fi
}

function hw-write-context() { # <dir> <stdin json>: refresh the context file (cwd, session id, and the rest the helper needs)
  local dir="$1" raw="$2" session="${CCXP_SESSION:-}" tmp
  jq -e 'type == "object"' >/dev/null 2>&1 <<<"$raw" || raw='{}'
  tmp="$(mktemp "$dir/context.XXXXXX")"
  jq --arg cwd "$PWD" --arg sid "$session" '. + {cwd: (.cwd // $cwd), session_id: (if (.session_id // "") != "" then .session_id else $sid end)}' <<<"$raw" > "$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$dir/context.json"
}

function hw-session-note() {
  if [[ -n "$(jq -r '.session_id // ""' "$1/context.json" 2>/dev/null)" ]]; then
    printf 'It stops by itself when this Claude Code session is no longer alive (checked every 30 s), or with /hud web off.'
  else
    printf 'Note: no session id is known here, so it runs without liveness checking; stop it with /hud web off.'
  fi
}

function hw-on() {
  local port="" dir raw="" pid i
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --port) port="${2:-}"; shift 2 || { hw-say "--port needs a number"; return 2; } ;;
      --port=*) port="${1#--port=}"; shift ;;
      *) hw-say "unknown argument: $1 (usage: /hud web on [--port N])"; return 2 ;;
    esac
  done
  if [[ -n "$port" ]]; then
    if ! [[ "$port" =~ ^[0-9]{4,5}$ ]] || (( 10#$port < 1024 || 10#$port > 65535 )); then hw-say "--port must be a number from 1024 to 65535"; return 2; fi
    port=$(( 10#$port ))
  fi
  command -v python3 >/dev/null 2>&1 || { hw-say "python3 is required and was not found"; return 1; }
  command -v jq >/dev/null 2>&1 || { hw-say "jq is required and was not found"; return 1; }
  dir="$(hw-state-dir)" || { hw-say "cannot find the profile dir"; return 1; }
  (umask 077; mkdir -p "$dir")
  chmod 700 "$dir" 2>/dev/null || true
  [[ -t 0 ]] || raw="$(cat)"
  hw-write-context "$dir" "$raw"

  if pid="$(hw-live "$dir")"; then
    hw-say "already running $(hw-url "$dir") pid $pid (context refreshed). $(hw-session-note "$dir")"
    if [[ -n "$port" && "$port" != "$(cat "$dir/port" 2>/dev/null)" ]]; then
      hw-say "it listens on port $(cat "$dir/port"), not $port; run /hud web off first to move it"
    fi
    return 0
  fi

  port="${port:-$HUD_WEB_DEFAULT_PORT}"
  ( cd "$dir" && exec nohup python3 "$_HW_SERVER" --port "$port" --state-dir "$dir" 3>&- >"$dir/server.log" 2>&1 </dev/null ) &
  disown 2>/dev/null || true
  for i in $(seq 1 50); do
    # No cleaning in this loop: a pid file that is not there yet is just "not started yet", never a stale one.
    if pid="$(hw-pid "$dir")" && kill -0 "$pid" 2>/dev/null && hw-is-ours "$pid" "$dir" && curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$port/healthz"; then
      hw-say "running http://127.0.0.1:$port/ (pid $pid). $(hw-session-note "$dir")"
      return 0
    fi
    sleep 0.1
  done
  hw-say "could not start on port $port: $(tr '\n' ' ' < "$dir/server.log" | cut -c1-300). If the port is taken, run /hud web on --port N with another port."
  rm -f "$dir/context.json"
  return 1
}

function hw-off() {
  local dir pid raw
  dir="$(hw-state-dir)" || { hw-say "cannot find the profile dir"; return 1; }
  if ! raw="$(hw-pid "$dir")"; then hw-clean "$dir"; hw-say "not running"; return 0; fi
  if ! kill -0 "$raw" 2>/dev/null; then hw-clean "$dir"; hw-say "not running (stale pid file removed)"; return 0; fi
  if ! hw-is-ours "$raw" "$dir"; then
    hw-clean "$dir"
    hw-say "pid $raw is not this server, left alone (stale pid file removed)"
    return 0
  fi
  pid="$raw"
  kill -TERM "$pid" 2>/dev/null || true
  for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  if kill -0 "$pid" 2>/dev/null && hw-is-ours "$pid" "$dir"; then kill -KILL "$pid" 2>/dev/null || true; fi
  hw-clean "$dir"; rm -f "$dir/context.json"
  hw-say "stopped (pid $pid)"
}

function hw-open() {
  local dir url opener
  dir="$(hw-state-dir)" || { hw-say "cannot find the profile dir"; return 1; }
  if ! hw-live "$dir" >/dev/null; then hw-say "not running; run /hud web on first"; return 1; fi
  url="$(hw-url "$dir")"
  hw-say "$url"
  opener="${HUD_WEB_OPEN_CMD:-}"
  if [[ -z "$opener" ]]; then
    if command -v open >/dev/null 2>&1; then opener=open; elif command -v xdg-open >/dev/null 2>&1; then opener=xdg-open; fi
  fi
  [[ -n "$opener" ]] && { "$opener" "$url" >/dev/null 2>&1 || true; }
  return 0
}

function hud-web() {
  local verb="${1:-}"
  [[ $# -gt 0 ]] && shift
  case "$verb" in
    on) hw-on "$@" ;;
    off) hw-off ;;
    status) hw-status ;;
    open) hw-open ;;
    *) hw-say "usage: /hud web on [--port N] | off | status | open"; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  hud-web "$@"
fi
