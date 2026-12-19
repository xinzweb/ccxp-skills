#!/usr/bin/env bats
# Per-session isolation, sub-task 6 (T20261212-295745): job-launch forwards CCXP_SESSION and CCXP_LEDGER_FILE and names jobs
# <label>.j<job>-<slug>; reconcile --alive-from-agents and job-status/resume count only this slot's label.
# Fake `claude` shim and scratch dirs only; never the real profile, ledger or ~/workspace/.bin.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME" "$BATS_TEST_TMPDIR/work" "$BATS_TEST_TMPDIR/bin"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_LEDGER_FILE CCXP_AGENTS_JSON_FILE CCXP_LEGACY_JOB_SLOT
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR"
  export CCXP_JOBS_DIR="$BATS_TEST_TMPDIR/jobs" FAKE_LOG="$BATS_TEST_TMPDIR/claude.log" FAKE_AGENTS_JSON="$BATS_TEST_TMPDIR/agents.json"
  cat > "$BATS_TEST_TMPDIR/bin/claude" <<'SHIM'
#!/usr/bin/env bash
{ echo "PWD=$PWD"; for a in "$@"; do echo "ARG=$a"; done; echo "--"; } >> "$FAKE_LOG"
case "$1" in
  agents) cat "$FAKE_AGENTS_JSON" ;;
  --bg) echo "backgrounded · ab12cd34 · x" ;;
esac
SHIM
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  D="$REPO_ROOT/agent-pairing/scripts"; L="$REPO_ROOT/hud/scripts/ledger.sh"; S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  PROMPT="$BATS_TEST_TMPDIR/p.md"; printf 'Goal: do a thing.\n' > "$PROMPT"
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
  cat > "$FAKE_AGENTS_JSON" <<'JSON'
[
  {"id":"a1","kind":"background","name":"alpha.j41-one","state":"working","startedAt":1},
  {"id":"b1","kind":"background","name":"beta.j41-two","state":"working","startedAt":2},
  {"id":"b2","kind":"background","name":"beta.j42-three","state":"blocked","startedAt":3},
  {"id":"l1","kind":"background","name":"j43-old","state":"working","startedAt":4},
  {"id":"a2","kind":"background","name":"alpha.j44-done","state":"done","startedAt":5}
]
JSON
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

ws() { printf '%s' "$BATS_TEST_TMPDIR/ws/$1"; }
two() { bash "$S" register --session s1 --pid "$P1" --cwd "$(ws alpha)" </dev/null; bash "$S" register --session s2 --pid "$P2" --cwd "$(ws beta)" </dev/null; }
flag_on() { mkdir -p "$REG"; : > "$REG/.isolation"; }
envof() { jq -r --arg k "$2" '.env[$k] // "-"' "$CCXP_JOBS_DIR/$1/settings.json"; }

@test "flag off: legacy name jN-slug, no CCXP_ variables forwarded unless already set" {
  run bash "$D/job-launch.sh" 52 "Fix it" "$PROMPT" --cwd "$BATS_TEST_TMPDIR/work"
  [ "$status" -eq 0 ]
  [[ "$output" == "JOB 52 name=j52-fix-it "* ]]
  [ "$(envof j52-fix-it CCXP_SESSION)" = - ]
  [ "$(envof j52-fix-it CCXP_LEDGER_FILE)" = - ]
  CCXP_SESSION=alpha CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/x/ledger.json" run bash "$D/job-launch.sh" 53 "Fix it" "$PROMPT" --cwd "$BATS_TEST_TMPDIR/work"
  [ "$status" -eq 0 ]
  [[ "$output" == "JOB 53 name=j53-fix-it "* ]]
  [ "$(envof j53-fix-it CCXP_SESSION)" = alpha ]
  [ "$(envof j53-fix-it CCXP_LEDGER_FILE)" = "$BATS_TEST_TMPDIR/x/ledger.json" ]
}

@test "flag on: named <label>.jN-slug and always forwards this session's label and ledger path" {
  flag_on; two
  CCXP_SESSION=alpha run bash "$D/job-launch.sh" 52 "Fix it" "$PROMPT" --cwd "$BATS_TEST_TMPDIR/work"
  [ "$status" -eq 0 ]
  [[ "$output" == "JOB 52 name=alpha.j52-fix-it "* ]]
  grep -q '^ARG=alpha.j52-fix-it$' "$FAKE_LOG"
  [ "$(envof alpha.j52-fix-it CCXP_SESSION)" = alpha ]
  [ "$(envof alpha.j52-fix-it CCXP_LEDGER_FILE)" = "$REG/alpha/ledger.json" ]
  [ "$(ls -l "$CCXP_JOBS_DIR/alpha.j52-fix-it/settings.json" | cut -c1-10)" = "-rw-------" ]
  CCXP_SESSION=beta run bash "$D/job-launch.sh" 52 "Fix it" "$PROMPT" --cwd "$BATS_TEST_TMPDIR/work"
  [[ "$output" == "JOB 52 name=beta.j52-fix-it "* ]]   # same number, other slot: no collision
  [ "$(envof beta.j52-fix-it CCXP_LEDGER_FILE)" = "$REG/beta/ledger.json" ]
}

@test "flag on, caller unresolved: plain name, nothing forwarded, no error" {
  flag_on; two
  run bash "$D/job-launch.sh" 52 "Fix it" "$PROMPT" --cwd "$BATS_TEST_TMPDIR/work"
  [ "$status" -eq 0 ]
  [[ "$output" == "JOB 52 name=j52-fix-it "* ]]
  [ "$(envof j52-fix-it CCXP_LEDGER_FILE)" = - ]
}

@test "reconcile --alive-from-agents (flag on) counts only this slot's label" {
  flag_on; two
  for n in 41 42 43 44; do CCXP_SESSION=alpha bash "$L" start "$n" "row $n" >/dev/null; done
  for n in 41 42 43;    do CCXP_SESSION=beta  bash "$L" start "$n" "row $n" >/dev/null; done
  export CCXP_AGENTS_JSON_FILE="$FAKE_AGENTS_JSON" CCXP_LEGACY_JOB_SLOT=none
  CCXP_SESSION=alpha run --separate-stderr bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  # alpha: 41 alive (alpha.j41); 42, 43, 44 are not (beta.j42 and plain j43 are not alpha's; alpha.j44 is done)
  [ "$(printf '%s\n' "$output" | cut -f1 | paste -sd, -)" = 42,43,44 ]
  CCXP_SESSION=beta run --separate-stderr bash "$L" reconcile --alive-from-agents
  [ "$(printf '%s\n' "$output" | cut -f1 | paste -sd, -)" = 43 ]   # beta: 41 and 42 alive, 43 (plain j43-) is not
}

@test "plain j<N>- names are read as the migrated slot's (CCXP_LEGACY_JOB_SLOT, default ccxp-skills)" {
  flag_on; two
  for n in 41 43; do CCXP_SESSION=alpha bash "$L" start "$n" "row $n" >/dev/null; done
  export CCXP_AGENTS_JSON_FILE="$FAKE_AGENTS_JSON"
  CCXP_SESSION=alpha CCXP_LEGACY_JOB_SLOT=alpha run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  [ -z "$output" ]                                   # 41 (alpha.j41) and 43 (plain j43) are both alive
  CCXP_SESSION=alpha CCXP_LEGACY_JOB_SLOT=other run bash "$L" reconcile --alive-from-agents
  [ "$(printf '%s\n' "$output" | cut -f1)" = 43 ]
}

@test "flag off: reconcile --alive-from-agents keeps counting plain j<N>- names only" {
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json" CCXP_AGENTS_JSON_FILE="$FAKE_AGENTS_JSON"
  for n in 41 43; do bash "$L" start "$n" "row $n" >/dev/null; done
  run bash "$L" reconcile --alive-from-agents
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | cut -f1)" = 41 ]    # only j43- is a plain name; labelled ones are not this (legacy) ledger's
}

@test "job-status lists this slot's jobs only; a bare number picks this slot's" {
  flag_on; two
  CCXP_SESSION=beta run bash "$D/job-status.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"#41 beta.j41-two"* && "$output" == *"#42 beta.j42-three"* ]]
  [[ "$output" != *alpha* && "$output" != *"j43-old"* ]]
  CCXP_SESSION=alpha run bash "$D/job-status.sh" 41
  [[ "$output" == "#41 alpha.j41-one working/-"* ]]
}

@test "job-status flag off: plain names only, as before" {
  run bash "$D/job-status.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "#43 j43-old working/- l1" ]
}

@test "ledger.sh job-slot: empty without the flag, the slot name with it, empty when unresolved" {
  run bash "$L" job-slot; [ "$status" -eq 0 ]; [ -z "$output" ]
  flag_on; two
  CCXP_SESSION=alpha run --separate-stderr bash "$L" job-slot; [ "$output" = alpha ]
  run --separate-stderr bash "$L" job-slot; [ -z "$output" ]
  CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/elsewhere/ledger.json" run bash "$L" job-slot; [ -z "$output" ]
}
