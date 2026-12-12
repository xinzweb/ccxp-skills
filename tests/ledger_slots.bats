#!/usr/bin/env bats
# ledger.sh on per-session slots (T20261212-150481; design T20261212-144625 sections 2 and 4). Scratch dirs only:
# CLAUDE_CONFIG_DIR, HOME and the sessions dir all point into BATS_TEST_TMPDIR; nothing reads the owner's real profile.

bats_require_minimum_version 1.5.0
load test_helper
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
SESSION="$REPO_ROOT/_session/session.sh"

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_LEDGER_FILE CCXP_PROFILE_DIR CCXP_DECISIONS_FILE CCXP_AUTHZ_FILE CCXP_LEDGER_ALL
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  PIDS=()
}

teardown() { local p; for p in "${PIDS[@]:-}"; do [[ -n "$p" ]] && kill "$p" 2>/dev/null || true; done; }

# reg <session-id> <repo>: register a live session (a sleeping process stands in for claude)
reg() {
  sleep 300 >/dev/null 2>&1 3>&- &
  local pid=$!; PIDS+=("$pid")
  bash "$SESSION" register --session "$1" --pid "$pid" --cwd "$BATS_TEST_TMPDIR/ws/$2" </dev/null
}
flag_on() { mkdir -p "$REG"; : > "$REG/.isolation"; }
as() { local s="$1"; shift; CCXP_SESSION="$s" bash "$LEDGER" "$@"; }

@test "flag absent: legacy ledger path, no slot folder, file prints the profile ledger" {
  reg a1 alpha
  run as a1 file
  [ "$status" -eq 0 ]; [ "$output" = "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
  as a1 start 1 "legacy job"
  [ -f "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
  [ ! -d "$REG/alpha" ]
}

@test "flag on: two sessions write only their own slot ledger and see only their own rows" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 start 1 "alpha job"; as b1 start 1 "beta job"; as b1 start 2 "beta two"
  [ "$(jq -c '[.running[].title]' "$REG/alpha/ledger.json")" = '["alpha job"]' ]
  [ "$(jq -c '[.running[].title]' "$REG/beta/ledger.json")" = '["beta job","beta two"]' ]
  [ ! -e "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]
  run as a1 show; [ "$(jq -c '[.running[].title]' <<<"$output")" = '["alpha job"]' ]
  run as b1 show; [ "$(jq -c '[.running[].title]' <<<"$output")" = '["beta job","beta two"]' ]
  run as a1 reply; [[ "$output" != *"beta"* ]]
  [ -f "$REG/alpha/ledger.md" ]
}

@test "counters are per session: both slots issue n1 and r numbers independently" {
  flag_on; reg a1 alpha; reg b1 beta
  [ "$(as a1 next add "a item")" = n1 ]; [ "$(as b1 next add "b item")" = n1 ]
  [ "$(as a1 ref next s)" = s1 ]; [ "$(as b1 ref next s)" = s1 ]
  [ "$(jq .ref_counters.n "$REG/alpha/ledger.json")" = 1 ]
}

@test "decisions, authz stay in the profile dir and are shared; the d counter lives in the decisions file" {
  flag_on; reg a1 alpha; reg b1 beta
  [ "$(as a1 decision add "use tabs" --quote "owner said tabs" | tail -1)" = d1 ]
  [ "$(as b1 decision add "use spaces" --quote "owner said spaces" | tail -1)" = d2 ]
  [ -f "$CLAUDE_CONFIG_DIR/ccxp-decisions.json" ]
  [ "$(jq .counter "$CLAUDE_CONFIG_DIR/ccxp-decisions.json")" = 2 ]
  [ ! -e "$REG/alpha/ccxp-decisions.json" ]; [ ! -e "$REG/beta/ccxp-decisions.json" ]
  [ "$(jq -r '.ref_counters | has("d")' "$REG/alpha/ledger.json" 2>/dev/null || echo false)" = false ]
  as a1 authz set ship_it yes --quote "ship it"
  [ -f "$CLAUDE_CONFIG_DIR/ccxp-authz.json" ]; [ ! -e "$REG/alpha/ccxp-authz.json" ]
  [ "$(as b1 authz show ship_it)" = yes ]
  run as b1 decision list; [[ "$output" == *"use tabs"* ]]
}

@test "CCXP_LEDGER_FILE override (a job) writes that slot but decisions stay profile-wide" {
  flag_on; reg a1 alpha
  mkdir -p "$REG/alpha"
  CCXP_LEDGER_FILE="$REG/alpha/ledger.json" bash "$LEDGER" start 7 "from a job"
  [ "$(jq -c '[.running[].job]' "$REG/alpha/ledger.json")" = '[7]' ]
  CCXP_LEDGER_FILE="$REG/alpha/ledger.json" bash "$LEDGER" decision add "pinned" --quote "q" >/dev/null
  [ -f "$CLAUDE_CONFIG_DIR/ccxp-decisions.json" ]; [ ! -e "$REG/alpha/ccxp-decisions.json" ]
}

@test "unresolvable caller with slots present: readers see an empty ledger, writers fail, nothing is created" {
  flag_on; reg a1 alpha
  run bash "$LEDGER" show
  [ "$status" -eq 0 ]; [ "$(jq '.running | length' <<<"$output")" = 0 ]
  run bash "$LEDGER" start 1 "stray"
  [ "$status" -ne 0 ]
  [ ! -e "$CLAUDE_CONFIG_DIR/ccxp-ledger.json" ]; [ ! -e "$REG/.none/ledger.json" ]
}

@test "file --md prints this session's ledger.md; prompts land in the slot" {
  flag_on; reg a1 alpha
  run as a1 file --md
  [ "$status" -eq 0 ]; [ "$output" = "$REG/alpha/ledger.md" ]
  printf 'do the thing\n' | as a1 start 3 "with prompt" --prompt-stdin
  [ -f "$REG/alpha/prompts/3.md" ]
  [ ! -e "$CLAUDE_CONFIG_DIR/ccxp-prompts/3.md" ]
  as a1 finish 3
  [ ! -e "$REG/alpha/prompts/3.md" ]
}

@test "show <label>:<ref> reads another slot read-only; unknown refs and slots fail" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 start 12 "alpha twelve"; as b1 start 12 "beta twelve"
  as b1 next add "beta next" >/dev/null
  before=$(cksum "$REG/beta/ledger.json")
  run as a1 show beta:r12
  [ "$status" -eq 0 ]
  [ "$(jq -r .ref <<<"$output")" = beta:r12 ]; [ "$(jq -r .title <<<"$output")" = "beta twelve" ]
  run as a1 show alpha:r12; [ "$(jq -r .title <<<"$output")" = "alpha twelve" ]
  run as a1 show beta:n1; [ "$(jq -r .text <<<"$output")" = "beta next" ]
  [ "$(jq -r .ref <<<"$output")" = beta:n1 ]
  [ "$(cksum "$REG/beta/ledger.json")" = "$before" ]
  as b1 thread add feat-x --title "feature x" >/dev/null
  run as a1 show beta:feat-x; [ "$status" -eq 0 ]; [ "$(jq -r .kind <<<"$output")" = thread ]
  run as a1 show beta:r99; [ "$status" -eq 1 ]
  run as a1 show nosuch:r1; [ "$status" -eq 1 ]
  run as a1 show "../x:r1"; [ "$status" -eq 2 ]
}

@test "sessions lists every slot with live state and counts; --rows qualifies refs" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 start 1 "alpha job"; as b1 next add "beta next" >/dev/null
  mkdir -p "$REG/gamma"; echo '{"schema":4,"running":[{"job":4,"title":"old"}]}' > "$REG/gamma/ledger.json"
  run as a1 sessions
  [ "$status" -eq 0 ]
  [[ "$output" == *$'alpha\tlive\trunning=1\tnext=0'* ]]
  [[ "$output" == *$'beta\tlive\trunning=0\tnext=1'* ]]
  [[ "$output" == *$'gamma\tidle\trunning=1\tnext=0'* ]]
  run as a1 sessions --rows
  [[ "$output" == *$'alpha:r1\trunning\talpha job'* ]]
  [[ "$output" == *$'beta:n1\tnext\tbeta next'* ]]
  [[ "$output" == *$'gamma:r4\trunning\told'* ]]
}

@test "move a Next item between slots keeps both counters; a decision move is refused (shared file)" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 next add "carry me" >/dev/null
  run as a1 move n1 --to-ledger "$REG/beta/ledger.json"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.next[0].text' "$REG/beta/ledger.json")" = "carry me" ]
  as a1 decision add "global rule" --quote "q" >/dev/null
  run as a1 move d1 --to-ledger "$REG/beta/ledger.json"
  [ "$status" -eq 2 ]
}

@test "slot ledgers need no registry when CCXP_LEDGER_FILE is set (job path) and show still works" {
  flag_on
  mkdir -p "$REG/solo"
  CCXP_LEDGER_FILE="$REG/solo/ledger.json" bash "$LEDGER" start 2 "bare job"
  run env CCXP_LEDGER_FILE="$REG/solo/ledger.json" bash "$LEDGER" show --brief
  [[ "$output" == *"running=1"* ]]
}

@test "flag absent: show with a colon argument is the plain show (remote reads need isolation)" {
  run bash "$LEDGER" show foo:bar
  [ "$status" -eq 0 ]
}

@test "flag on, unresolvable reader never falls back to the legacy ledger" {
  echo '{"schema":4,"running":[{"job":9,"title":"legacy row"}]}' > "$CLAUDE_CONFIG_DIR/ccxp-ledger.json"
  flag_on; reg a1 alpha
  run bash "$LEDGER" show
  [ "$(jq '.running | length' <<<"$output")" = 0 ]
}

@test "flag on: --all, --mine, --repo and CCXP_LEDGER_ALL are no-ops (no filter, no footer, same output)" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 start 1 "alpha job"; as a1 next add "alpha item" >/dev/null; as b1 start 1 "beta job"
  base=$(as a1 reply)
  [[ "$base" != *"other sessions"* ]]
  [ "$(as a1 reply --all)" = "$base" ]
  [ "$(as a1 reply --mine)" = "$base" ]
  [ "$(as a1 reply --repo beta)" = "$base" ]
  [ "$(CCXP_LEDGER_ALL=1 as a1 reply)" = "$base" ]
  run as a1 show --repo beta; [ "$(jq -c '[.running[].title]' <<<"$output")" = '["alpha job"]' ]
  run as a1 thread list --repo beta; [ "$status" -eq 0 ]
  as a1 scope r1 other-repo   # a row stamped with another repo is still shown: nothing filters on repo
  [[ "$(as a1 reply --repo alpha)" == *"alpha job"* ]]
  [[ "$(as a1 reply --mine)" == *"alpha job"* ]]
}

@test "flag on: reconcile reports every running row of this slot, no ownership filter" {
  flag_on; reg a1 alpha; reg b1 beta
  as a1 start 1 "alpha one"; as a1 start 2 "alpha two"; as b1 start 1 "beta one"
  run as a1 reconcile --alive 2
  [ "$status" -eq 0 ]
  [[ "$output" == 1$'\t'"alpha one"* ]]; [[ "$output" != *"alpha two"* ]]
  [ "$(jq -c '[.running[] | has("session")]' "$REG/alpha/ledger.json")" = '[false,false]' ]   # no ownership stamp in a slot
}
