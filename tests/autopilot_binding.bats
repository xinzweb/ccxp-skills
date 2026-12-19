#!/usr/bin/env bats
# The autopilot binding and the active repo as autopilot target (T20261214-213302; d100000031, d100000034):
# session.sh autopilot-bind, active-resolve, autopilot-state.sh start/resume/off/target, and the /repo switch refusal
# while this session is bound. Hermetic: temp profile, temp sessions dir, temp git repos with an origin; never a real record.

load test_helper
AP="$REPO_ROOT/autopilot/scripts/autopilot-state.sh"
SESS="$REPO_ROOT/_session/session.sh"
REPOS="$REPO_ROOT/_repos/repos.sh"
ACTIVE="$REPO_ROOT/_repos/active.sh"

mkrepo() { # <dir> <owner/name|-> : git repo with dev/TODO and an optional origin
  mkdir -p "$1/dev/TODO"
  git -C "$1" init -q .
  git_identity "$1"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000001: t\n' >"$1/dev/TODO/T20260101-000001-t.md"
  printf '# Queue\n\n- [T20260101-000001](T20260101-000001-t.md): t\n' >"$1/dev/TODO/queue.md"
  git -C "$1" add -A && git -C "$1" commit -q -m init
  if [ "$2" != - ]; then git -C "$1" remote add origin "git@github.com:$2.git"; fi
}

setup() {
  umask 077
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export HOME="$BATS_TEST_TMPDIR/home"; mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"; mkdir -p "$CLAUDE_CONFIG_DIR"
  export CCXP_SESSIONS_DIR="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  unset CCXP_SESSION CCXP_REPO AUTOPILOT_STATE_FILE AUTOPILOT_CONFIG_FILE AUTOPILOT_HISTORY_FILE AUTOPILOT_TARGET_ROOT AUTOPILOT_REPO_ROOT AP_TARGET
  unset CCXP_ACTIVE_SESSION_OFF
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/pointer"
  export AUTOPILOT_NOW="2026-12-14T10:00:00Z" AUTOPILOT_TODAY="2026-12-14"
  unset SLACK_WEBHOOK_URL SLACK_WEBHOOK_URL_DEV
  soft_switch_allow_all
  mkrepo "$ROOT/here" acme/here
  mkrepo "$ROOT/there" acme/there
  mkrepo "$ROOT/third" acme/third
  mkrepo "$ROOT/plain" -
  bash "$REPOS" scan "$ROOT" >/dev/null
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
  bash "$SESS" register --session s1 --pid "$P1" --cwd "$ROOT/here" </dev/null
  bash "$SESS" register --session s2 --pid "$P2" --cwd "$ROOT/third" </dev/null
  export CCXP_SESSION=s1
  cd "$ROOT/here"
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

_ap() { bash "$AP" "$@"; }
bind() { bash "$SESS" autopilot-bind; }
set_active() { bash "$SESS" active-repo "$1" "${2:-}"; }
dd_of() { ap_data_dir_of "$1"; }
state_of() { jq -r .status "$(dd_of "$1")/state.json"; }

# --- session.sh --------------------------------------------------------------------------------

@test "autopilot-bind sets, prints and clears only its own field of this session's record" {
  before="$(jq -S 'del(.autopilot_bind)' "$CCXP_SESSIONS_DIR/s1.json")"
  run bash "$SESS" autopilot-bind acme/there "$ROOT/there"
  [ "$status" -eq 0 ]
  run bind
  [ "$output" = "$(printf 'acme/there\t%s' "$ROOT/there")" ]
  [ "$(jq -S 'del(.autopilot_bind)' "$CCXP_SESSIONS_DIR/s1.json")" = "$before" ]
  [ "$(jq -c .autopilot_bind "$CCXP_SESSIONS_DIR/s2.json")" = null ]    # another session's record is untouched
  [ "$(stat -c %a "$CCXP_SESSIONS_DIR/s1.json" 2>/dev/null || stat -f %Lp "$CCXP_SESSIONS_DIR/s1.json")" = 600 ]
  bash "$SESS" autopilot-bind --clear
  [ -z "$(bind)" ]
  [ "$(jq 'has("autopilot_bind")' "$CCXP_SESSIONS_DIR/s1.json")" = false ]
}

@test "autopilot-bind refuses a relative path or a missing slug and writes nothing" {
  run bash "$SESS" autopilot-bind acme/there relative/path
  [ "$status" -eq 2 ]
  run bash "$SESS" autopilot-bind "" "$ROOT/there"
  [ "$status" -eq 2 ]
  [ -z "$(bind)" ]
}

@test "autopilot-bind and active_repo_path survive a re-register of the same session" {
  bash "$SESS" autopilot-bind acme/there "$ROOT/there"
  set_active there "$ROOT/there"
  bash "$SESS" register --session s1 --pid "$P1" --cwd "$ROOT/here" </dev/null
  [ "$(bind | cut -f1)" = acme/there ]
  [ "$(bash "$SESS" active-repo --path)" = "$ROOT/there" ]
  [ "$(bash "$SESS" active-repo)" = there ]
}

@test "active-repo with a path stores it, a clear drops both, a relative path is refused" {
  set_active there "$ROOT/there"
  [ "$(bash "$SESS" active-repo --path)" = "$ROOT/there" ]
  run bash "$SESS" active-repo there relative
  [ "$status" -eq 2 ]
  bash "$SESS" active-repo --clear
  [ -z "$(bash "$SESS" active-repo)" ]; [ -z "$(bash "$SESS" active-repo --path)" ]
}

@test "without a resolvable record the bind command fails and prints nothing" {
  export CCXP_SESSION=nobody
  cd "$BATS_TEST_TMPDIR"        # outside every repo: the cwd-repo fallback of whoami finds no session either
  run bash "$SESS" autopilot-bind
  [ "$status" -ne 0 ]; [ -z "$output" ]
}

# --- active-resolve ----------------------------------------------------------------------------

@test "active-resolve: path first, else the exact registered name, else the cwd repo; the pointer file is ignored" {
  run bash "$ACTIVE" resolve; [ "$output" = "$ROOT/here" ]                  # nothing set: cwd repo
  printf '%s\n' "$ROOT/third" >"$CCXP_ACTIVE_REPO_FILE"                    # a pointer written by someone else
  run bash "$ACTIVE" resolve; [ "$output" = "$ROOT/here" ]
  set_active there                                                          # name only: exact registry match
  run bash "$ACTIVE" resolve; [ "$output" = "$ROOT/there" ]
  set_active there "$ROOT/there"
  run bash "$ACTIVE" resolve; [ "$output" = "$ROOT/there" ]
}

@test "active-resolve: an unknown, ambiguous or gone name falls back to the cwd repo with a reason, never a guess" {
  set_active ther                                                           # a prefix of "there" must not match
  run bash "$ACTIVE" resolve
  [[ "$output" == *"not a registered repo"* ]]; [[ "$output" == *"$ROOT/here" ]]
  mkdir -p "$ROOT/sub"; mkrepo "$ROOT/sub/there" acme/there2
  bash "$REPOS" scan "$ROOT" --depth 2 >/dev/null
  set_active there
  run bash "$ACTIVE" resolve
  [[ "$output" == *"matches 2 registered repos"* ]]; [[ "$output" == *"$ROOT/here" ]]
  set_active third "$ROOT/gone"
  rm -rf "$ROOT/third"
  run bash "$ACTIVE" resolve
  [[ "$output" == *"$ROOT/here" ]]
}

# --- autopilot-state.sh ------------------------------------------------------------------------

@test "start binds the active repo, writes the state there and nothing in the cwd repo" {
  set_active there "$ROOT/there"
  run _ap start
  [ "$status" -eq 0 ]; [ "$output" = started ]
  [ "$(bind)" = "$(printf 'acme/there\t%s' "$ROOT/there")" ]
  [ "$(state_of "$ROOT/there")" = on ]
  [ ! -e "$(dd_of "$ROOT/here")/state.json" ]
}

@test "start with no active repo binds the cwd repo" {
  run _ap start
  [ "$output" = started ]
  [ "$(bind | cut -f2)" = "$ROOT/here" ]
  [ "$(state_of "$ROOT/here")" = on ]
}

@test "start with an unresolvable active repo uses the cwd repo and says why" {
  set_active gonefolder
  run _ap start
  [[ "$output" == *"not a registered repo"* ]]; [[ "$output" == *started* ]]
  [ "$(bind | cut -f2)" = "$ROOT/here" ]
}

@test "a repo without origin is keyed local-<folder>-<hash>" {
  set_active plain "$ROOT/plain"
  _ap start >/dev/null
  [[ "$(bind | cut -f1)" =~ ^local-plain-[0-9a-f]{8}$ ]]
}

@test "bound: every later call from another cwd acts on the bound repo, and a changed active repo does not move it" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  set_active third "$ROOT/third"
  cd "$ROOT/plain"
  run _ap status; [ "$output" = on ]
  run _ap target; [ "$output" = "bound acme/there ($ROOT/there)" ]
  run _ap target --path; [ "$output" = "$ROOT/there" ]
  run _ap start; [ "$output" = dispatch ]
  [ "$(bind | cut -f2)" = "$ROOT/there" ]
  run _ap report; [[ "$output" == *"repo: bound acme/there ($ROOT/there)"* ]]
  [ ! -e "$(dd_of "$ROOT/third")/state.json" ]
}

@test "unbound: target names the repo it would use; status and config show never bind" {
  set_active there "$ROOT/there"
  run _ap target; [ "$output" = "not bound (target acme/there ($ROOT/there))" ]
  run _ap status; [ "$output" = off ]
  run _ap config-show; [ "$status" -eq 0 ]
  run _ap config-set daily_cycle_cap 7; [ "$status" -eq 0 ]
  [ -f "$(dd_of "$ROOT/there")/config.json" ]; [ ! -e "$(dd_of "$ROOT/here")/config.json" ]
  [ -z "$(bind)" ]
}

@test "paused: start prints the hint and binds nothing; resume binds like on" {
  set_active there "$ROOT/there"
  _ap start >/dev/null; _ap pause >/dev/null
  bash "$SESS" autopilot-bind --clear
  run _ap start; [ "$output" = paused ]
  [ -z "$(bind)" ]
  run _ap resume; [ "$output" = dispatch ]
  [ "$(bind | cut -f2)" = "$ROOT/there" ]
}

@test "stale on state in a new session: before next_wake_at already-on, after it dispatch, and the session binds" {
  # s1 runs and crashes; s2 (new record, no binding) has the same active repo
  set_active there "$ROOT/there"
  _ap start >/dev/null
  _ap record progress 0 T20260101-000001 >/dev/null           # arms next_wake_at 60 s ahead
  export CCXP_SESSION=s2
  set_active there "$ROOT/there"
  [ -z "$(bind)" ]
  run _ap start; [ "$output" = already-on ]
  [ "$(bind | cut -f2)" = "$ROOT/there" ]
  bash "$SESS" autopilot-bind --clear
  AUTOPILOT_NOW="2026-12-14T10:05:00Z" run _ap start; [ "$output" = dispatch ]
  [ "$(bind | cut -f2)" = "$ROOT/there" ]
}

@test "off clears the binding: normal route" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  run _ap off
  [[ "$output" == off* ]]
  [ -z "$(bind)" ]
  [ "$(state_of "$ROOT/there")" = off ]
}

@test "off clears the binding with a missing dispatch clone, no wake and an already-off state" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  jq '.dispatch_clone_path = "/nonexistent/clone"' "$(dd_of "$ROOT/there")/state.json" >"$BATS_TEST_TMPDIR/s" && mv "$BATS_TEST_TMPDIR/s" "$(dd_of "$ROOT/there")/state.json"
  run _ap off
  [ "$status" -eq 0 ]; [[ "$output" == "off /nonexistent/clone" ]]
  [ -z "$(bind)" ]
  bash "$SESS" autopilot-bind acme/there "$ROOT/there"        # a leftover binding with the run already off
  run _ap off
  [ "$output" = noop ]; [ -z "$(bind)" ]
}

@test "off clears the binding with a missing state file and with a gone bound folder" {
  bash "$SESS" autopilot-bind acme/there "$ROOT/there"
  run _ap off
  [ "$output" = noop ]; [ -z "$(bind)" ]
  set_active there "$ROOT/there"
  _ap start >/dev/null
  mv "$ROOT/there" "$ROOT/there-moved"
  run _ap off
  [ "$status" -eq 0 ]; [ "$output" != noop ]
  [ "$(jq -r .status "$CLAUDE_CONFIG_DIR/ccxp-autopilot/acme--there/state.json")" = off ]
  [ -z "$(bind)" ]
}

@test "the docs name the binding, the target and the stale cases" {
  grep -q 'binding.md' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'target --path' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'ScheduleWakeup(stop: true)' "$REPO_ROOT/autopilot/binding.md"
  grep -q 'already-on' "$REPO_ROOT/autopilot/binding.md"
  grep -q 'exit 8\|Exit 8' "$REPO_ROOT/repo/SKILL.md"
  grep -q "run /autopilot off first" "$REPO_ROOT/repo/SKILL.md"
  ! grep -q '(`/drive`, `/task stage`, `/task top`, `/task bottom`, `/task sweep`, `/autopilot`) still acts' "$REPO_ROOT/repo/SKILL.md"
}

# --- /repo switch while bound ------------------------------------------------------------------

@test "a bound session is refused in every switch form, nothing is written" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  before="$(cat "$CCXP_SESSIONS_DIR/s1.json")"
  for a in "third" "-" "--clear" "--reset" "here" ""; do
    run bash "$REPOS" switch $a
    [ "$status" -eq 8 ] || { echo "arg=[$a] status=$status out=$output"; false; }
    [[ "$output" == "autopilot binding exists (autopilot on for acme/there); run /autopilot off first" ]]
  done
  [ ! -e "$CCXP_ACTIVE_REPO_FILE" ]
  [ "$(cat "$CCXP_SESSIONS_DIR/s1.json")" = "$before" ]
  _ap pause >/dev/null
  run bash "$REPOS" switch third
  [ "$status" -eq 8 ]; [[ "$output" == *"autopilot paused for acme/there"* ]]
}

@test "after off the switch works again" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  _ap off >/dev/null
  run bash "$REPOS" switch third
  [ "$status" -eq 0 ]
  [ "$(bash "$SESS" active-repo)" = third ]; [ "$(bash "$SESS" active-repo --path)" = "$ROOT/third" ]
}

@test "another session's binding, an unbound session and a missing record do not block a switch" {
  # s2 is bound, s1 (this session) is not
  CCXP_SESSION=s2 bash "$SESS" autopilot-bind acme/there "$ROOT/there"
  run bash "$REPOS" switch third
  [ "$status" -eq 0 ]
  # no resolvable record at all
  export CCXP_SESSION=nobody
  cd "$BATS_TEST_TMPDIR"
  run bash "$REPOS" switch there
  [ "$status" -eq 0 ]
}

# --- failures stay loud (review round 1) --------------------------------------------------------

@test "start fails non-zero and binds nothing when the state cannot be written" {
  set_active there "$ROOT/there"
  mkdir -p "$(dd_of "$ROOT/there")"; chmod 500 "$(dd_of "$ROOT/there")"
  run _ap start
  chmod 700 "$(dd_of "$ROOT/there")"
  [ "$status" -ne 0 ]
  [ -z "$(bind)" ]
}

@test "a start with no session record to bind to still starts and says so on stderr" {
  export CCXP_SESSION=nobody
  cd "$BATS_TEST_TMPDIR"; mkrepo "$BATS_TEST_TMPDIR/solo" -; cd "$BATS_TEST_TMPDIR/solo"
  run _ap start
  [ "$status" -eq 0 ]
  [[ "$output" == *started* ]]; [[ "$output" == *"could not bind this session"* ]]
}

@test "the switch refusal names the real state when the bound run is already off" {
  bash "$SESS" autopilot-bind acme/there "$ROOT/there"
  run bash "$REPOS" switch third
  [ "$status" -eq 8 ]
  [[ "$output" == "autopilot binding exists (autopilot off for acme/there); run /autopilot off first" ]]
}

@test "off with an unwritable state still clears the binding and exits non-zero" {
  set_active there "$ROOT/there"
  _ap start >/dev/null
  chmod 400 "$(dd_of "$ROOT/there")/state.json"; chmod 500 "$(dd_of "$ROOT/there")"
  run _ap off
  chmod 700 "$(dd_of "$ROOT/there")"; chmod 600 "$(dd_of "$ROOT/there")/state.json"
  [ "$status" -ne 0 ]
  [ -z "$(bind)" ]
}
