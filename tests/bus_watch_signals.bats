#!/usr/bin/env bats
# Graceful ending of the bus Stop hook (T20261220-279524). Claude Code showed "Stop hook failed / The hook exited with code 144"
# (128 + signal 16, SIGURG on macOS) when it ended the async watcher with a signal. Every ending that is not a note delivery
# must be a quiet exit 0 with the pid file removed; exit 2 stays for a delivery. The fake parent starts the watcher the way a
# harness does and sends the signal (tests/fixtures/fake_parent.py).

load test_helper

BUS="$REPO_ROOT/_bus/bus.sh"
SESS="$REPO_ROOT/_session/session.sh"
FP="$REPO_ROOT/tests/fixtures/fake_parent.py"

setup_file() {
  export BATS_NO_PARALLELIZE_WITHIN_FILE=true
}

setup() {
  umask 077
  export CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/bus"
  export HOME="$BATS_TEST_TMPDIR/h"
  P="$BATS_TEST_TMPDIR/profiles"
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work"
  export CCXP_BUS_PROFILE_DIRS="$P/prof-home:$P/prof-work"
  unset NOW CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH
  export CCXP_BUS_SESSION_PID="$$"
  as home init --name home >/dev/null
  as work init --name work >/dev/null
  as home deliver --register </dev/null
  as work deliver --register </dev/null
  PIDF="$CCXP_BUS_ROOT/watch/work.pid"
}

teardown() { pkill -f "$BATS_TEST_TMPDIR" 2>/dev/null || true; }

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
# fake <fake_parent args...> -- run the work profile's watcher under the fake parent
fake() { CLAUDE_CONFIG_DIR="$P/prof-work" BUS_WATCH_POLL="${POLL:-0.2}" python3 "$FP" --pidfile "$PIDF" "$@" -- bash "$BUS" watch; }

# ---- one test per signal: exit 0, pid file gone --------------------------------------------------------

watch_ends_on() {
  run fake --signal "$1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"alive=1"* ]]
  [[ "$output" == *"rc=0"* ]]
  [ ! -e "$PIDF" ]
}
@test "watch ends on SIGHUP with exit 0 and removes its pid file" { watch_ends_on HUP; }
@test "watch ends on SIGINT with exit 0 and removes its pid file" { watch_ends_on INT; }
@test "watch ends on SIGQUIT with exit 0 and removes its pid file" { watch_ends_on QUIT; }
@test "watch ends on SIGTERM with exit 0 and removes its pid file" { watch_ends_on TERM; }
@test "watch ends on SIGURG with exit 0 and removes its pid file" { watch_ends_on URG; }
@test "watch ends on SIGPIPE with exit 0 and removes its pid file" { watch_ends_on PIPE; }
@test "watch ends on SIGUSR1 with exit 0 and removes its pid file" { watch_ends_on USR1; }
@test "watch ends on SIGUSR2 with exit 0 and removes its pid file" { watch_ends_on USR2; }

@test "a signal is handled at once, not after the poll sleep" {
  POLL=31 run fake --signal TERM
  [[ "$output" == *"rc=0"* ]]
  el="$(sed -n 's/^elapsed=//p' <<<"$output")"
  [ "${el%.*}" -lt 3 ]
  [ ! -e "$PIDF" ]
}

@test "the poll sleep does not outlive the killed watcher" {
  POLL=31 run fake --signal TERM
  [[ "$output" == *"rc=0"* ]]
  sleep 0.3
  ! pgrep -f '^sleep 31$' >/dev/null
}

@test "a closed stdin is not an ending: the watcher keeps waiting until it is signalled" {
  run fake --signal TERM --hold 1.5
  [[ "$output" == *"alive=1"* ]]
  [[ "$output" == *"rc=0"* ]]
}

@test "a signal before the pid file exists still ends with exit 0 and leaves no pid file" {
  run bash -c "CLAUDE_CONFIG_DIR='$P/prof-work' python3 '$FP' --signal TERM --hold 0 -- bash '$BUS' watch"
  [[ "$output" == *"rc=0"* || "$output" == *"rc=-15"* ]] # bash not yet in the function: the default action may still apply
  [ ! -e "$PIDF" ]
}

# ---- what stays as it was ---------------------------------------------------------------------------------

@test "a delivery still exits 2 with the note on stderr and removes the pid file" {
  run fake --then "CLAUDE_CONFIG_DIR='$P/prof-home' bash '$BUS' send --to work 'wake up' >/dev/null"
  [[ "$output" == *"rc=2"* ]]
  [[ "$output" == *"wake up"* ]]
  [ ! -e "$PIDF" ]
}

@test "a second watcher leaves at once with exit 0 and does not touch the first one's pid file" {
  ( CLAUDE_CONFIG_DIR="$P/prof-work" BUS_WATCH_POLL=0.2 exec python3 "$FP" --signal TERM --hold 6 -- bash "$BUS" watch ) >"$BATS_TEST_TMPDIR/first.out" 2>&1 &
  for _ in $(seq 1 60); do [ -e "$PIDF" ] && break; sleep 0.1; done
  first="$(cat "$PIDF")"
  s=$SECONDS
  run fake                                              # no signal: the second watcher ends by itself
  [[ "$output" == *"rc=0"* ]]; [ $((SECONDS - s)) -lt 4 ]
  [ "$(cat "$PIDF")" = "$first" ]                      # the leaving watcher never removes a pid file it does not own
  kill -TERM "$first"
  for _ in $(seq 1 60); do [ ! -e "$PIDF" ] && break; sleep 0.1; done
  [ ! -e "$PIDF" ]
}

@test "an orphaned watcher (its starter gone) leaves with exit 0 and removes its pid file" {
  sh -c 'sleep 3 & echo $!' >"$BATS_TEST_TMPDIR/orph"
  sleep 0.3
  [ "$(ps -o ppid= -p "$(cat "$BATS_TEST_TMPDIR/orph")" | tr -d ' ')" = 1 ] || skip "this system does not reparent orphans to pid 1"
  CLAUDE_CONFIG_DIR="$P/prof-work" BUS_WATCH_POLL=0.2 sh -c "bash '$BUS' watch </dev/null >/dev/null 2>&1 & echo \$! > '$BATS_TEST_TMPDIR/wpid'"
  for _ in $(seq 1 60); do [ -s "$BATS_TEST_TMPDIR/wpid" ] && break; sleep 0.1; done
  w="$(cat "$BATS_TEST_TMPDIR/wpid")"
  for _ in $(seq 1 80); do kill -0 "$w" 2>/dev/null || break; sleep 0.1; done
  ! kill -0 "$w" 2>/dev/null
  [ ! -e "$PIDF" ]
}

@test "watch still gives up quietly (exit 0) at its deadline" {
  BUS_WATCH_SECS=1 run fake --hold 0
  [[ "$output" == *"rc=0"* ]]
  [ ! -e "$PIDF" ]
}

# ---- session.sh touch: always exit 0 -----------------------------------------------------------------------

stuck_jq() {
  mkdir -p "$BATS_TEST_TMPDIR/shim"
  printf '#!/bin/sh\nsleep 6\n' > "$BATS_TEST_TMPDIR/shim/jq"; chmod +x "$BATS_TEST_TMPDIR/shim/jq"
  export PATH="$BATS_TEST_TMPDIR/shim:$PATH"
}

@test "session.sh touch exits 0 at its own deadline when the work hangs" {
  stuck_jq
  s=$SECONDS
  SESSION_TOUCH_MAX=1 run bash "$SESS" touch --session s1 --pid $$ </dev/null
  [ "$status" -eq 0 ]; [ -z "$output" ]; [ $((SECONDS - s)) -lt 4 ]
}

touch_ends_on() {
  stuck_jq
  run python3 "$FP" --signal "$1" --hold 0.5 -- bash "$SESS" touch --session s1 --pid $$
  [[ "$output" == *"rc=0"* ]]
}
@test "session.sh touch ends on SIGHUP with exit 0 when the work hangs" { touch_ends_on HUP; }
@test "session.sh touch ends on SIGINT with exit 0 when the work hangs" { touch_ends_on INT; }
@test "session.sh touch ends on SIGQUIT with exit 0 when the work hangs" { touch_ends_on QUIT; }
@test "session.sh touch ends on SIGTERM with exit 0 when the work hangs" { touch_ends_on TERM; }
@test "session.sh touch ends on SIGURG with exit 0 when the work hangs" { touch_ends_on URG; }
@test "session.sh touch ends on SIGPIPE with exit 0 when the work hangs" { touch_ends_on PIPE; }

@test "session.sh touch still heartbeats and still reads the hook JSON from stdin" {
  reg="$HOME/reg"; mkdir -p "$reg"
  run bash -c "printf '%s' '{\"session_id\":\"s7\",\"cwd\":\"$BATS_TEST_TMPDIR\"}' | CLAUDE_CONFIG_DIR='$P/prof-work' bash '$SESS' touch --pid $$"
  [ "$status" -eq 0 ]
  [ -n "$(find "$P/prof-work" -name 's7.json' 2>/dev/null)" ]
}

# ---- hooks.json: the wake-up label --------------------------------------------------------------------------

@test "both watch hooks keep async, asyncRewake and the timeout, and label the wake as a bus note" {
  for q in '.hooks.Stop[0].hooks[0]' '.hooks.SessionStart[1].hooks[1]'; do
    run jq -r "$q | [.async, .asyncRewake, .timeout, .rewakeSummary, .rewakeMessage] | map(tostring) | join(\"|\")" "$REPO_ROOT/hooks/hooks.json"
    [ "$output" = 'true|true|28800|Bus note from another session|A note arrived on the bus:' ]
  done
}
