#!/usr/bin/env bash
# idle-watch.sh run [--alerts] [--once] | status
#
# The idle check without a model (T20261226-181125, replaces the ScheduleWakeup of "Idle wake"): the ccxp-agent persona
# runs `run` as ONE background Bash command of the session (run_in_background). It loops in the shell and ENDS only when
# there is something to report, one line per finding; the harness then wakes the model, which handles the lines and
# starts it again. Read-only toward the repo, GitHub, the ledger, the mailbox and the routine claims; it writes only its
# own small state files. `idle-wake.sh plan` says when to start it and owns the off switches.
#
# Findings (stdout):
#   ci-failure <run-id> <url> <workflow>   an unhandled failed run (the rules of ci-failures.sh plan)
#   routine-due <routine> <key>            a due routine of the working repo (`routine-due.sh list`; never claimed here)
#   usage-mode <old> -> <new>              the usage mode changed
#   bus-notes <n>                          unread cross-account notes (counted, not read)
#   alerts-check due                       only with --alerts (a session that can read Slack), at its own interval
#   check-broken <check> (twice in a row)  a check failed two passes running (said once per streak)
#
#   run      a first pass at once, then one every interval. --once: one pass, no lock, no loop (for a hand check).
#            One watcher per Claude Code process: <profile>/ccxp-idle/watch-<its pid>.lock names the watcher. A dead
#            watcher is replaced; a watcher whose process ended leaves by itself, recording nothing.
#            The interval is wall-clock, so a machine that slept checks right after it wakes. While the idle check is
#            off or autopilot is on it waits and checks nothing.
#   status   one line: "running pid <n> last-check <epoch>" or "stopped".
#
# Repos checked for CI: the repo this session acts on (else the working directory's), plus {"repos": ["<path>", ...]}
# of the idle config.json. Each with the GH_CONFIG_DIR of a shell started in it (_repos/gh-config.sh).
# State: <profile>/ccxp-idle/watch-known (reported runs and routines, shared by the sessions) and, per session beside
# idle-wake's next-at: watch-bus, watch-fail-*.
# Test hooks: CCXP_IDLE_SECONDS (interval), CCXP_IDLE_TICK (sleep step, 30 s), CCXP_SESSION_PID (the owner process).
set -euo pipefail

_WT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=idle-wake.sh
. "$_WT_DIR/idle-wake.sh"
# shellcheck source=../../_repos/active.sh
. "$_WT_DIR/../../_repos/active.sh"
# shellcheck source=../../_repos/gh-config.sh
. "$_WT_DIR/../../_repos/gh-config.sh"

IWT_CALL_SECS=60     # one network or script call never runs longer: a hang must not silence the watcher
IWT_KNOWN_LINES=500  # remembered findings kept

function iwt-known-file() { echo "$(iw-dir)/watch-known"; }
function iwt-is-known() { grep -qxF -- "$1" "$(iwt-known-file)" 2>/dev/null; }

function iwt-found() { FOUND+="$1"$'\n'; }
# iwt-stage <state file> [value]: what a pass wants kept (no value = remove), written only once it counts (iwt-commit).
function iwt-stage() { STAGE+="$1"$'\t'"${2:-}"$'\n'; }
function iwt-commit() {
  local f v
  while IFS=$'\t' read -r f v; do
    [ -n "$f" ] || continue
    if [ -n "$v" ]; then echo "$v" >"$f"; else rm -f "$f"; fi
  done <<<"$STAGE"
}
function iwt-remember() { REMEMBER+="$1"$'\n'; }

function iwt-text() { printf '%s' "$1" | tr -d '\000-\037\177' | cut -c1-200; }

# iwt-result <check> <exit code>: the second failure in a row is a finding; later ones are silent until it works again.
function iwt-result() {
  local name="$1" rc="$2" f n=0
  f="$SDIR/watch-fail-$(printf '%s' "$name" | cksum | cut -d' ' -f1)"
  if [ "$rc" = 0 ]; then iwt-stage "$f"; return 0; fi
  [ -r "$f" ] && n="$(cat "$f")"
  [[ "$n" =~ ^[0-9]{1,6}$ ]] || n=0
  n=$((10#$n + 1)); iwt-stage "$f" "$n"
  [ "$n" != 2 ] || iwt-found "check-broken $name (twice in a row)"
  return 0
}

# The repos whose CI is checked, one path per line, each once.
function iwt-repos() {
  local cfg p; cfg="$(iw-dir)/config.json"
  {
    active-resolve 2>/dev/null || true
    [ ! -r "$cfg" ] || jq -r '.repos[]? | strings' "$cfg" 2>/dev/null || true
  } | while IFS= read -r p; do
    [ -d "$p" ] && git -C "$p" remote get-url origin >/dev/null 2>&1 && (cd "$p" && pwd -P)
  done | awk '!seen[$0]++'
}

# Runs in a subshell: prints ci-failures.sh plan lines of one repo; non-zero when GitHub gave no answer.
function iwt-ci-plan() {
  local dir="$1" gd branch runs status
  cd "$dir" || exit 1
  gd="$(gh-config-dir "$dir")"
  [ -z "$gd" ] || export GH_CONFIG_DIR="$gd"
  export GH_PROMPT_DISABLED=1
  branch="$(gh-config-run-timeout "$IWT_CALL_SECS" gh repo view --json defaultBranchRef --jq .defaultBranchRef.name 3>&-)" || exit 1
  [ -n "$branch" ] || exit 1
  # one listing for each way a run goes wrong (gh takes one --status at a time), as nightly-check does
  runs="$(for status in failure timed_out startup_failure; do
      gh-config-run-timeout "$IWT_CALL_SECS" gh run list --status "$status" --limit 20 \
        --json databaseId,workflowName,event,headBranch,createdAt,url 3>&- || exit 1
    done | jq -s 'add')" || exit 1
  # no cap here: runs already reported but never recorded must not hide newer ones; iwt-check-ci caps what it reports
  printf '%s' "$runs" | CCXP_CI_JOB_CAP=999999 bash "$_WT_DIR/ci-failures.sh" plan --default-branch "$branch" --todo-dir "$dir/dev/TODO" 2>/dev/null || exit 1
}

function iwt-check-ci() {
  local dir out rc kind id wf url cap n=0
  cap="$(bash "$_WT_DIR/ci-job-cap.sh")"
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    rc=0; out="$(iwt-ci-plan "$dir" 2>/dev/null)" || rc=$?
    iwt-result "ci $dir" "$rc"
    [ "$rc" = 0 ] || continue
    while IFS=$'\t' read -r kind id wf url; do
      [ "$kind" = dispatch ] && [[ "$id" =~ ^[0-9]+$ ]] || continue
      iwt-is-known "ci $id" && continue
      [ "$n" -lt "$cap" ] || break # the next pass takes the following batch
      n=$((n + 1))
      iwt-found "ci-failure $id $(iwt-text "$url") $(iwt-text "$wf")"; iwt-remember "ci $id"
    done <<<"$out"
  done < <(iwt-repos)
}

# The working directory's routines only: that is where the persona's `routine-due.sh claim` looks.
function iwt-check-routines() {
  local out rc=0 name key top
  top="$(git rev-parse --show-toplevel 2>/dev/null || pwd -P)"
  out="$(gh-config-run-timeout "$IWT_CALL_SECS" bash "$_WT_DIR/routine-due.sh" list 2>/dev/null 3>&-)" || rc=$?
  iwt-result routines "$rc"
  [ "$rc" = 0 ] || return 0
  while read -r name key; do
    [ -n "$key" ] && [ "$key" != every ] || continue # every: routines are never claimed as jobs
    iwt-is-known "routine $top $name $key" && continue
    iwt-found "routine-due $name $key"; iwt-remember "routine $top $name $key"
  done <<<"$out"
}

function iwt-mode() { bash "$_WT_DIR/usage-mode.sh" 2>/dev/null | head -n 1; }

function iwt-check-mode() {
  local m; m="$(iwt-mode)" || m=""
  if [ -z "$m" ]; then iwt-result usage-mode 1; return 0; fi
  iwt-result usage-mode 0
  if [ -n "$MODE" ] && [ "$m" != "$MODE" ]; then iwt-found "usage-mode $MODE -> $m"; fi
  MODE="$m"
}

# Counts only (`bus.sh status`), so the notes stay unread for the session.
function iwt-check-bus() {
  local out n=0 last=0 f="$SDIR/watch-bus"
  out="$(gh-config-run-timeout "$IWT_CALL_SECS" bash "$_WT_DIR/../../_bus/bus.sh" status --json </dev/null 2>/dev/null 3>&-)" || out=""
  [ -z "$out" ] || n="$(jq -r '.unread // 0' <<<"$out" 2>/dev/null || echo 0)"
  [[ "$n" =~ ^[0-9]{1,6}$ ]] || n=0
  [ -r "$f" ] && last="$(cat "$f")"
  [[ "$last" =~ ^[0-9]{1,6}$ ]] || last=0
  [ "$n" -le "$last" ] || iwt-found "bus-notes $n"
  iwt-stage "$f" "$n"
}

function iwt-check-alerts() {
  bash "$_WT_DIR/alerts-due.sh" check --peek >/dev/null 2>&1 && iwt-found "alerts-check due"
  return 0
}

# One pass. Sets FOUND (finding lines), REMEMBER (reported ids) and STAGE (state writes). $1 = 1: also the alerts check.
function iwt-pass() {
  FOUND=""; REMEMBER=""; STAGE="" # no write and no mkdir in a pass: a folder moved meanwhile must stay gone
  iwt-check-ci
  iwt-check-routines
  iwt-check-mode
  iwt-check-bus
  [ "$1" != 1 ] || iwt-check-alerts
}

function iwt-report() {
  local f tmp; f="$(iwt-known-file)"
  printf '%s' "$FOUND"
  [ -n "$REMEMBER" ] || return 0
  printf '%s' "$REMEMBER" >>"$f"
  tmp="$f.tmp.$$"
  tail -n "$IWT_KNOWN_LINES" "$f" >"$tmp" && mv -f "$tmp" "$f"
}

# Seconds between alerts checks: config.json alerts_minutes (never below 5), else the interval.
function iwt-alerts-seconds() {
  local cfg m=""; cfg="$(iw-dir)/config.json"
  [ ! -r "$cfg" ] || m="$(jq -r '(.alerts_minutes // empty) | numbers | floor' "$cfg" 2>/dev/null || true)"
  if [[ "$m" =~ ^[0-9]{1,4}$ ]]; then m=$((10#$m)); [ "$m" -ge 5 ] || m=5; echo $((m * 60)); else echo "$1"; fi
}

# Is this watcher to check now? Off switches and autopilot make it wait.
function iwt-active() {
  [ -z "$(iw-disabled)" ] && iw-watching && ! iw-autopilot-on
}

function iwt-cleanup() {
  [ -z "${IWT_SLEEP:-}" ] || kill "$IWT_SLEEP" 2>/dev/null || true
  [ -n "${IWT_LOCK:-}" ] && [ "$(iw-lock-field 1 "$IWT_LOCK")" = "$$" ] && rm -f "$IWT_LOCK"
  return 0
}

# Does what this watcher prints still reach a session: it holds its lock, its Claude Code process lives, and its state
# folder was not moved away (an anchor rename).
function iwt-heard() {
  [ -d "$SDIR" ] && [ -d "$(iw-dir)" ] || return 1
  [ "$(iw-lock-field 1 "$IWT_LOCK")" = "$$" ] || return 1
  if [ -n "$1" ]; then iw-pid-live "$1" "$2"; else [ "$(ps -o ppid= -p "$$" 2>/dev/null | tr -d ' ')" != 1 ]; fi
}

# Locks left by killed watchers of ended processes.
function iwt-prune-locks() {
  local f o
  for f in "$1"/watch-*.lock; do
    [ -f "$f" ] || continue
    o="$(iw-lock-field 3 "$f")"
    [ -z "$o" ] || iw-pid-live "$o" "$(iw-lock-field 4 "$f")" || rm -f "$f"
  done
}

function iwt-run() {
  local once=0 alerts=0 gap agap next anext now tick="${CCXP_IDLE_TICK:-30}" owner ostart due_alerts
  while [ $# -gt 0 ]; do
    case "$1" in
      --once) once=1 ;;
      --alerts) alerts=1 ;;
      *) echo "idle-watch: unknown argument $1" >&2; return 2 ;;
    esac
    shift
  done
  local nf; nf="$(iw-next-file)" || { echo "idle-watch: no profile dir; set CCXP_IDLE_DIR" >&2; return 3; }
  SDIR="$(dirname "$nf")"; MODE=""
  if [ "$once" = 1 ]; then
    iwt-active || return 0
    mkdir -p "$SDIR" "$(iw-dir)" || { echo "idle-watch: cannot write $SDIR" >&2; return 3; }
    iwt-pass "$alerts"; iwt-commit; iwt-report; return 0
  fi
  mkdir -p "$SDIR" || { echo "idle-watch: cannot write $SDIR" >&2; return 3; }
  iw-watcher-live && return 0
  owner="$(iw-owner-pid)"; ostart="$(iw-pid-start "$owner")"
  IWT_LOCK="$(iw-lock-file "$owner")"; IWT_SLEEP=""
  mkdir -p "$(dirname "$IWT_LOCK")" || { echo "idle-watch: cannot write $(dirname "$IWT_LOCK")" >&2; return 3; }
  iwt-prune-locks "$(dirname "$IWT_LOCK")"
  local self; self="$(iw-pid-start "$$")"
  iw-lock-write "$IWT_LOCK" "$$" "$self" "$owner" "$ostart" 0
  trap iwt-cleanup EXIT
  trap 'exit 0' HUP INT TERM
  gap="${CCXP_IDLE_SECONDS:-$(( $(iw-minutes) * 60 ))}"
  agap="$(iwt-alerts-seconds "$gap")"
  MODE="$(iwt-mode)" || MODE=""
  now="$(date +%s)"; next="$now"; anext=$((now + agap))
  while :; do
    iwt-heard "$owner" "$ostart" || return 0
    now="$(date +%s)"
    if [ "$now" -ge "$next" ] && iwt-active; then
      due_alerts=0
      if [ "$alerts" = 1 ] && [ "$now" -ge "$anext" ]; then due_alerts=1; anext=$((now + agap)); fi
      iwt-pass "$due_alerts"
      # a pass can be slow: what nobody would hear is not recorded, so another watcher still reports it
      iwt-heard "$owner" "$ostart" || return 0
      iwt-commit
      if [ -n "$FOUND" ]; then iwt-report; return 0; fi
      iw-lock-write "$IWT_LOCK" "$$" "$self" "$owner" "$ostart" "$now"
      next=$((now + gap))
    fi
    sleep "$tick" 3>&- & IWT_SLEEP=$!
    wait "$IWT_SLEEP" 2>/dev/null || true
    IWT_SLEEP=""
  done
}

function iwt-status() {
  local f
  if iw-watcher-live; then f="$(iw-lock-file)"; echo "running pid $(iw-lock-field 1 "$f") last-check $(iw-lock-field 5 "$f")"; else echo stopped; fi
}

function idle-watch() {
  case "${1:-}" in
    run) shift; iwt-run "$@" ;;
    status) iwt-status ;;
    *) echo "usage: idle-watch.sh run [--alerts] [--once] | status" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  idle-watch "$@"
fi
