#!/usr/bin/env bats
# One definition of "running now" (T20261219-245633): a started job, not a "(reserved)" number reservation.
# The HUD (hud-data.sh --json), ledger.sh (show, reply, check, render, ccxp-ledger.md) and dop-gate.sh must agree on one fixture.

bats_require_minimum_version 1.5.0
load test_helper
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
HUD="$REPO_ROOT/hud/scripts/hud-data.sh"
GATE="$REPO_ROOT/agent-pairing/scripts/dop-gate.sh"
RUNNING_LIB="$REPO_ROOT/hud/scripts/ledger-running.sh"

setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hud-cache" XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/no-xdg"
  export HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/hud-behind" HUD_QUEUE_STATE_DIR="$BATS_TEST_TMPDIR/hud-queue" HUD_HWM_SYNC=1 HUD_NIGHTLY_OFF=1 HUD_TREND_OFF=1
  export HUD_VERSION_STATE_DIR="$BATS_TEST_TMPDIR/hud-version" HUD_VERSION_REMOTE="$BATS_TEST_TMPDIR/no-such-remote"
  export LAST_INPUT_STATE_DIR="$BATS_TEST_TMPDIR/last-input"
  isolate_claimant_state
  unset GH_CONFIG_DIR
  REPO="$BATS_TEST_TMPDIR/repo"; mkdir -p "$REPO/dev/TODO"; git -C "$REPO" init -q -b main
}

hud_json() { printf '{"cwd":"%s","session_id":"sess1"}' "$REPO" | bash "$HUD" --json; }
gate_count() { bash -c "source '$RUNNING_LIB'; lr-gate-count '$CCXP_LEDGER_FILE' '${1:-}'"; }

# the dispatcher's real shape: reserve numbers with `job next`
reserve() { local i; for i in "$@"; do bash "$LEDGER" job next >/dev/null; done; }

@test "reserved-only ledger: HUD running is empty (READY), gate counts 0, ledger.sh lists no Running" {
  reserve 1 2 3 4
  [ "$(hud_json | jq '.ledger.running | length')" = "0" ]
  [ "$(gate_count)" = "0" ]
  [ "$(bash "$LEDGER" show | jq '.running | length')" = "0" ]
  [ "$(bash "$LEDGER" show --brief)" = "running=0 parked=0 next=0" ]
  run bash "$LEDGER" reply --no-footer
  [[ "$output" != *Running* ]]
  [[ "$output" != *"(reserved)"* ]]
  run bash "$LEDGER" render
  [[ "$output" != *"(reserved)"* ]]
  grep -q '^## Running (0)' "${CCXP_LEDGER_FILE%.json}.md"
}

@test "show has no reserved key when nothing is reserved (output shape unchanged)" {
  bash "$LEDGER" start 1 "x"
  [ "$(bash "$LEDGER" show | jq 'has("reserved")')" = "false" ]
}

@test "reserved numbers stay reserved: never reused, and show names them" {
  reserve 1 2
  [ "$(bash "$LEDGER" show | jq -c '.reserved')" = "[1,2]" ]
  [ "$(bash "$LEDGER" show | jq '.next_job')" = "3" ]
  [ "$(bash "$LEDGER" job next)" = "3" ]
}

@test "reserved plus one real job: every place counts 1" {
  reserve 1 2 3
  bash "$LEDGER" start 2 "real job"
  [ "$(hud_json | jq '.ledger.running | length')" = "1" ]
  [ "$(hud_json | jq -c '[.ledger.running[].job]')" = "[2]" ]
  [ "$(gate_count)" = "1" ]
  [ "$(bash "$LEDGER" show | jq -c '[.running[].job]')" = "[2]" ]
  run bash "$LEDGER" reply --no-footer
  [[ "$output" == *"r2 "* ]]
  [[ "$output" != *"r1 "* ]]
  grep -q '^## Running (1)' "${CCXP_LEDGER_FILE%.json}.md"
}

@test "the gate and the HUD agree on one mixed fixture (reserved, real, autopilot)" {
  cat >"$CCXP_LEDGER_FILE" <<'JSON'
{"schema":4,"lifetime_jobs":5,"running":[
 {"job":1,"title":"(reserved)","flags":""},
 {"job":2,"title":"(reserved)","flags":""},
 {"job":3,"title":"real a","flags":""},
 {"job":4,"title":"real b","flags":"repo-changing"},
 {"job":5,"title":"loop","flags":"autopilot"}],"next":[],"parked":[],"threads":[]}
JSON
  # HUD band counts every started row (the autopilot one too, as before); the gate leaves the autopilot row to max_dop.
  [ "$(hud_json | jq '.ledger.running | length')" = "3" ]
  [ "$(gate_count)" = "2" ]
  [ "$(gate_count 3)" = "1" ]   # the job being launched is skipped
  # the details WORK row and the profile total skip autopilot rows: the same number the gate uses
  [ "$(hud_json | jq '[.ledger.running[] | select(.flags | split(",") | index("autopilot") | not)] | length')" = "$(gate_count)" ]
}

@test "the profile total (running_total) skips reserved rows too" {
  jq -n '{running:[{job:1,title:"(reserved)",flags:""},{job:2,title:"x",flags:""}]}' >"$CCXP_LEDGER_FILE"
  run bash -c "source '$RUNNING_LIB'; jq -c \"\$LEDGER_JQ_RUNNING\"'[(.running // [])[] | select(type == \"object\") | select(started and (autopilot | not))] | length' '$CCXP_LEDGER_FILE'"
  [ "$output" = "1" ]
}

@test "start turns a reservation into a running row; finish removes it; reconcile still sees reserved rows" {
  reserve 1
  bash "$LEDGER" start 1 "now real"
  [ "$(hud_json | jq '.ledger.running | length')" = "1" ]
  bash "$LEDGER" finish 1
  [ "$(hud_json | jq '.ledger.running | length')" = "0" ]
  [ "$(bash "$LEDGER" job next)" = "2" ]
  # a dead reservation is still cleaned by reconcile (it reads the raw rows)
  run bash "$LEDGER" reconcile --alive 99
  [ "$status" -eq 0 ]
  [[ "$output" == *"(reserved)"* ]]
}

@test "ledger.sh check: a reserved row needs no context, no reply line and no task" {
  reserve 1 2
  printf 'nothing running\n' >"$BATS_TEST_TMPDIR/reply.txt"
  run bash "$LEDGER" check "$BATS_TEST_TMPDIR/reply.txt"
  [ "$status" -eq 0 ]
}
