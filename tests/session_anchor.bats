#!/usr/bin/env bats
# _session/session.sh anchors (T20261212-574891; design T20261212-346166 sections 1 and 5). Scratch dirs only; never the real profile.

load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_ANCHOR
  S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  mkdir -p "$BATS_TEST_TMPDIR/ws/plain-dir" "$BATS_TEST_TMPDIR/ws/hubrepo/dev"
  git init -q "$BATS_TEST_TMPDIR/ws/alpha"
  git -C "$BATS_TEST_TMPDIR/ws/alpha" remote add origin "git@github.com:acme/alpha.git"
  git init -q "$BATS_TEST_TMPDIR/ws/hubrepo"
  git -C "$BATS_TEST_TMPDIR/ws/hubrepo" remote add origin "git@github.com:acme/hubrepo.git"
  printf '# Hub\n\n## Members\n- acme/alpha\n' > "$BATS_TEST_TMPDIR/ws/hubrepo/dev/HUB.md"
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID; spawn_sleeper 300; P3=$SPAWNED_PID
}

teardown() { kill "$P1" "$P2" "$P3" 2>/dev/null || true; }

ws() { printf '%s' "$BATS_TEST_TMPDIR/ws/$1"; }
reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$(ws "$3")" </dev/null; }
field() { jq -r ".$2" "$REG/$1.json"; }
flag_on() { mkdir -p "$REG"; : > "$REG/.isolation"; }

@test "default anchor: repo name, hub name, and the folder basename for a non-repo folder" {
  reg s1 "$P1" alpha; reg s2 "$P2" hubrepo; reg s3 "$P3" plain-dir
  [ "$(field s1 anchor)" = alpha ]; [ "$(field s1 label)" = alpha ]; [ "$(field s1 anchor_status)" = bound ]
  [ "$(field s2 anchor)" = hubrepo ]
  [ "$(field s3 anchor)" = plain-dir ]
  [ "$(field s1 active_repo)" = "" ]
}

@test "CCXP_ANCHOR names the session and is the label and slot" {
  flag_on
  CCXP_ANCHOR=reachy-mini reg s1 "$P1" alpha
  [ "$(field s1 anchor)" = reachy-mini ]; [ "$(field s1 label)" = reachy-mini ]; [ "$(field s1 slot)" = reachy-mini ]
  [ -d "$REG/reachy-mini" ]
  CCXP_ANCHOR=x run bash "$S" register --session s2 --pid "$P2" --cwd "$(ws alpha)" --anchor viaflag </dev/null
  [ "$(field s2 anchor)" = viaflag ]
}

@test "invalid anchor names are ignored with a warning and fall back to the default" {
  for bad in ".hidden" "-lead" "has space" "a/b" "Upper" "snake_case" "dot.ted" "$(printf 'x%.0s' $(seq 1 33))"; do
    rm -f "$REG"/*.json
    CCXP_ANCHOR="$bad" run reg s1 "$P1" alpha
    [[ "$output" == *"ignoring invalid CCXP_ANCHOR"* ]]
    [ "$(field s1 anchor)" = alpha ]
  done
  CCXP_ANCHOR="$(printf 'x%.0s' $(seq 1 32))" run reg s9 "$P2" alpha
  [ "$(field s9 anchor)" = "$(printf 'x%.0s' $(seq 1 32))" ]
}

@test "held anchor: the second session is refused, told the free anchors, and runs unanchored" {
  flag_on; mkdir -p "$REG/old-anchor"
  reg s1 "$P1" alpha
  run reg s2 "$P2" alpha
  [[ "$output" == *'"alpha" is held by a live session'* ]]
  [[ "$output" == *"Free anchors: old-anchor"* ]]
  [[ "$output" == *"CCXP_ANCHOR=<free anchor> ccx"* ]]
  [ "$(field s2 anchor)" = "" ]; [ "$(field s2 anchor_status)" = refused ]; [ "$(field s2 refused_anchor)" = alpha ]
  [ "$(field s2 label)" = "unanchored-$P2" ]
  [ "$(field s1 anchor)" = alpha ]
}

@test "a dead holder's anchor is takeable, and its folder is found again" {
  flag_on
  reg s1 "$P1" alpha
  kill "$P1"; wait "$P1" 2>/dev/null || true
  run reg s2 "$P2" alpha
  [ -z "$output" ]
  [ "$(field s2 anchor)" = alpha ]
  [ "$(ls -d "$REG"/*/ | wc -l | tr -d ' ')" = 1 ]
}

@test "a default anchor from a mixed-case repo name is the bus-safe key; the same key is one anchor and the second is refused" {
  mkdir -p "$(ws Pointer_X)"
  reg s1 "$P1" Pointer_X
  [ "$(field s1 anchor)" = pointer-x ]; [ "$(field s1 slot)" = pointer-x ]
  CCXP_ANCHOR=pointer-x run reg s2 "$P2" alpha
  [[ "$output" == *"is held"* ]]
  [ "$(field s2 anchor_status)" = refused ]
}

@test "--resume (same session id, new process) and /clear (new id, same process) keep the anchor" {
  CCXP_ANCHOR=pointer reg s1 "$P1" alpha
  # /clear: a new session id in the same process, no CCXP_ANCHOR in the env of the re-registering hook
  reg s1b "$P1" plain-dir
  [ "$(field s1b anchor)" = pointer ]
  [ "$(jq -c '.aliases | index("s1") != null' "$REG/s1b.json")" = true ]
  # --resume: the old process is gone, same session id, new pid, no env anchor: bound anchor is kept
  kill "$P1"; wait "$P1" 2>/dev/null || true
  reg s1b "$P2" plain-dir
  [ "$(field s1b anchor)" = pointer ]
}

@test "a rename in the running process sticks across touch" {
  reg s1 "$P1" alpha
  run bash "$S" anchor renamed --session s1; [ "$status" -eq 0 ]
  bash "$S" touch --session s1 --pid "$P1" </dev/null
  [ "$(field s1 anchor)" = renamed ]
}

@test "a child process of the holder joins the anchor instead of being refused" {
  CCXP_ANCHOR=pointer reg s1 "$P1" alpha
  # a nested claude: the holder pid is its ancestor (the test shell's own pid chain is faked with the holder = this shell)
  jq --argjson me "$$" --arg ps "$(ps -o lstart= -p $$ | sed -e 's/^ *//' -e 's/ *$//' -e 's/  */ /g')" '.pid = $me | .pid_start = $ps' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  run bash -c 'bash "$0" register --session s2 --pid $$ --cwd "$1" --anchor pointer </dev/null' "$S" "$(ws alpha)"
  [ -z "$output" ]
  [ "$(field s2 anchor)" = pointer ]; [ "$(field s2 child_of)" = s1 ]
}

@test "anchor with no name prints the current anchor; unresolved exits 1" {
  reg s1 "$P1" alpha
  run bash "$S" anchor --session s1; [ "$output" = alpha ]
  run bash "$S" anchor --session nope; [ "$status" -eq 1 ]
}

@test "rename: validates, refuses a held name with the free list, moves the folder, keeps the old name as an alias" {
  flag_on
  reg s1 "$P1" alpha; CCXP_ANCHOR=beta reg s2 "$P2" alpha
  mkdir -p "$REG/alpha" && echo '{"rows":1}' > "$REG/alpha/ledger.json"
  run bash "$S" anchor "bad name" --session s1; [ "$status" -eq 2 ]
  run bash "$S" anchor beta --session s1; [ "$status" -eq 3 ]; [[ "$output" == *"held by a live session"* ]]
  run bash "$S" anchor gamma --session s1; [ "$status" -eq 0 ]; [ "$output" = gamma ]
  [ -f "$REG/gamma/ledger.json" ]; [ ! -e "$REG/alpha" ]
  [ "$(field s1 anchor)" = gamma ]; [ "$(field s1 slot)" = gamma ]
  [ "$(jq -c '.aliases | index("alpha") != null' "$REG/s1.json")" = true ]
  CCXP_SESSION=alpha run bash "$S" whoami --field session; [ "$output" = s1 ]
}

@test "an unanchored session binds to a free anchor with /session anchor" {
  reg s1 "$P1" alpha; reg s2 "$P2" alpha >/dev/null
  run bash "$S" anchor second --session s2; [ "$status" -eq 0 ]
  [ "$(field s2 anchor)" = second ]; [ "$(field s2 anchor_status)" = bound ]
  [ -z "$(field s2 refused_anchor | grep -v '^null$')" ]
}

@test "session/scripts/anchor.sh wraps session.sh anchor" {
  reg s1 "$P1" alpha
  run bash "$REPO_ROOT/session/scripts/anchor.sh" --session s1; [ "$output" = alpha ]
  run bash "$REPO_ROOT/session/scripts/anchor.sh" gamma --session s1; [ "$output" = gamma ]
}

@test "a renamed session's old name never shadows a live session that took that name" {
  reg s1 "$P1" alpha
  bash "$S" anchor gamma --session s1 >/dev/null
  CCXP_ANCHOR=alpha reg s9 "$P2" plain-dir
  CCXP_SESSION=alpha run bash "$S" whoami --field session; [ "$output" = s9 ]
}

@test "a child cannot rename the shared anchor; renaming the parent moves the child's record too" {
  CCXP_ANCHOR=pointer reg s1 "$P1" alpha
  jq --argjson me "$$" --arg ps "$(ps -o lstart= -p $$ | sed -e 's/^ *//' -e 's/ *$//' -e 's/  */ /g')" '.pid = $me | .pid_start = $ps' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  run bash -c 'bash "$0" register --session s2 --pid $$ --cwd "$1" --anchor pointer </dev/null' "$S" "$(ws alpha)"
  run bash "$S" anchor other --session s2; [ "$status" -eq 3 ]
  run bash "$S" anchor renamed --session s1; [ "$status" -eq 0 ]
  [ "$(field s2 anchor)" = renamed ]; [ "$(field s2 label)" = renamed ]
}

@test "an explicit --anchor beats the bound anchor of the same process; a stale child_of is dropped" {
  reg s1 "$P1" alpha
  run bash "$S" register --session s1 --pid "$P1" --cwd "$(ws alpha)" --anchor explicit </dev/null
  [ "$(field s1 anchor)" = explicit ]
  [ "$(field s1 child_of)" = null ]
}
