#!/usr/bin/env bats
# _session/session.sh — the per-session registry (T20261211-599533). Temp dirs only; never the real profile.

load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR
  S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  mkdir -p "$BATS_TEST_TMPDIR/ws"
  # two repos with an origin remote, and one without
  for r in alpha beta; do
    git init -q "$BATS_TEST_TMPDIR/ws/$r"
    git -C "$BATS_TEST_TMPDIR/ws/$r" remote add origin "git@github.com:acme/$r.git"
  done
  mkdir -p "$BATS_TEST_TMPDIR/ws/plain"
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID; spawn_sleeper 300; P3=$SPAWNED_PID
}

teardown() { kill "$P1" "$P2" "$P3" 2>/dev/null || true; }

ws() { printf '%s' "$BATS_TEST_TMPDIR/ws/$1"; }
reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$(ws "$3")" </dev/null; }
field() { jq -r ".$2" "$REG/$1.json"; }

@test "register writes a mode-600 record with repo basename as label" {
  run reg s1 "$P1" alpha
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(field s1 label)" = alpha ]
  [ "$(field s1 repo)" = acme/alpha ]
  [ "$(field s1 pid)" = "$P1" ]
  [ "$(field s1 schema)" = 1 ]
  [ "$(jq -c .aliases "$REG/s1.json")" = '[]' ]
  m="$(stat -c %a "$REG/s1.json" 2>/dev/null || stat -f %Lp "$REG/s1.json")"
  [ "$m" = 600 ]
  [ -z "$(ls -A "$REG" | grep '^\.tmp' || true)" ]
}

@test "a second live session on one repo is refused the anchor (no silent -2); another repo keeps its name" {
  reg s1 "$P1" alpha
  run reg s2 "$P2" alpha
  [[ "$output" == *'"alpha" is held by a live session'* ]]
  [ "$(field s1 label)" = alpha ]
  [ "$(field s2 label)" = "unanchored-$P2" ]
  [ -z "$(field s2 anchor)" ]; [ "$(field s2 anchor_status)" = refused ]
  kill "$P3"; wait "$P3" 2>/dev/null || true
  reg s4 "$$" beta
  [ "$(field s4 label)" = beta ]
}

@test "a dead session's label is free again" {
  reg s1 "$P1" alpha
  kill "$P1"; wait "$P1" 2>/dev/null || true
  reg s2 "$P2" alpha
  [ "$(field s2 label)" = alpha ]
}

@test "pid reuse: a live pid whose start time differs is not live" {
  reg s1 "$P1" alpha
  jq '.pid_start = "Mon Jan  1 00:00:00 1990"' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  run bash "$S" list
  [ -z "$output" ]
  run bash "$S" list --all
  [[ "$output" == *dead* ]]
  reg s2 "$P2" alpha
  [ "$(field s2 label)" = alpha ]
}

@test "label is kept for the life of the session across touch" {
  reg s1 "$P1" alpha; CCXP_ANCHOR=alpha-two reg s2 "$P2" alpha
  run bash "$S" touch --session s2 --pid "$P2" </dev/null
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(field s2 label)" = alpha-two ]
}

@test "touch updates last_seen_ts and registers an unknown session" {
  reg s1 "$P1" alpha
  jq '.last_seen_ts = 1' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  bash "$S" touch --session s1 --pid "$P1" </dev/null
  [ "$(field s1 last_seen_ts)" -gt 1000 ]
  bash "$S" touch --session s9 --pid "$P2" </dev/null
  [ -f "$REG/s9.json" ]
}

@test "/clear: same pid, new session id updates in place and keeps the old id as an alias" {
  reg s1 "$P1" alpha
  started="$(field s1 started_at)"
  reg s1b "$P1" alpha
  [ ! -f "$REG/s1.json" ]
  [ "$(field s1b label)" = alpha ]
  [ "$(field s1b aliases)" != "" ]
  [ "$(jq -c .aliases "$REG/s1b.json")" = '["s1"]' ]
  [ "$(field s1b started_at)" = "$started" ]
  reg s1c "$P1" alpha
  [ "$(jq -c .aliases "$REG/s1c.json")" = '["s1","s1b"]' ]
  [ "$(ls "$REG"/*.json | wc -l | tr -d ' ')" = 1 ]
}

@test "/resume of an old id under a new process keeps the label" {
  reg s1 "$P1" alpha
  kill "$P1"; wait "$P1" 2>/dev/null || true
  reg s1 "$P2" alpha
  [ "$(field s1 label)" = alpha ]
  [ "$(field s1 pid)" = "$P2" ]
}

@test "sweep removes dead records older than 7 days and keeps recent and live ones" {
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  kill "$P1"; wait "$P1" 2>/dev/null || true
  jq '.last_seen_ts = 1' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  jq '.last_seen_ts = 1' "$REG/s2.json" > "$REG/s2.tmp" && mv "$REG/s2.tmp" "$REG/s2.json"   # live: kept despite age
  run bash "$S" sweep
  [ "$status" -eq 0 ]
  [ ! -f "$REG/s1.json" ]; [ -f "$REG/s2.json" ]
  reg s3 "$P3" alpha
  kill "$P3"; wait "$P3" 2>/dev/null || true
  bash "$S" sweep
  [ -f "$REG/s3.json" ]   # dead but fresh
}

@test "register sweeps old dead records" {
  reg s1 "$P1" alpha
  kill "$P1"; wait "$P1" 2>/dev/null || true
  jq '.last_seen_ts = 1' "$REG/s1.json" > "$REG/s1.tmp" && mv "$REG/s1.tmp" "$REG/s1.json"
  reg s2 "$P2" beta
  [ ! -f "$REG/s1.json" ]
}

@test "register reads the hook JSON from stdin" {
  run bash -c "printf '%s' '{\"hook_event_name\":\"SessionStart\",\"session_id\":\"hk1\",\"cwd\":\"$(ws alpha)\"}' | CCXP_SESSION_PID=$P1 bash '$S' register"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(field hk1 label)" = alpha ]
  [ "$(field hk1 pid)" = "$P1" ]
}

@test "whoami 1: CCXP_SESSION env wins (id or label)" {
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  CCXP_SESSION=s2 run bash "$S" whoami --session s1
  [ "$output" = beta ]
  CCXP_SESSION=alpha run bash "$S" whoami
  [ "$output" = alpha ]
}

@test "whoami 2: the hook session id, including an alias" {
  reg s1 "$P1" alpha; reg s1b "$P1" alpha
  run bash "$S" whoami --session s1b
  [ "$output" = alpha ]
  run bash "$S" whoami --session s1
  [ "$output" = alpha ]
}

@test "whoami 3: process ancestry to the claude pid beats the cwd" {
  reg s1 "$P1" alpha; CCXP_ANCHOR=alpha-two reg s2 "$P2" alpha
  CCXP_SESSION_PID="$P2" run bash "$S" whoami --cwd "$(ws alpha)"
  [ "$output" = alpha-two ]
  CCXP_SESSION_PID="$P2" run bash "$S" whoami --field session
  [ "$output" = s2 ]
}

@test "whoami 3: finds a real ancestor process named claude" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"; ln -s "$(command -v bash)" "$BATS_TEST_TMPDIR/bin/claude"
  run "$BATS_TEST_TMPDIR/bin/claude" -c 'ps -o comm= -p $$'
  [[ "$output" == *claude* ]] || skip "this platform does not report the symlink name"
  cat > "$BATS_TEST_TMPDIR/run.sh" <<E
#!/usr/bin/env bash
bash "$S" register --session anc --cwd "$(ws alpha)" </dev/null
bash "$S" whoami --field session
E
  run "$BATS_TEST_TMPDIR/bin/claude" "$BATS_TEST_TMPDIR/run.sh"
  [ "$output" = anc ]
}

@test "whoami 4: the cwd repo when exactly one live session has it" {
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run bash "$S" whoami --cwd "$(ws beta)"
  [ "$output" = beta ]
  reg s3 "$P3" beta
  run bash "$S" whoami --cwd "$(ws beta)"
  [ "$status" -eq 1 ]; [ -z "$output" ]
}

@test "whoami 5: none (exit 1, no output) when nothing matches or there is no registry" {
  run bash "$S" whoami --cwd "$(ws plain)"
  [ "$status" -eq 1 ]; [ -z "$output" ]
  reg s1 "$P1" alpha
  run bash "$S" whoami --cwd "$(ws plain)"
  [ "$status" -eq 1 ]; [ -z "$output" ]
}

@test "whoami ignores a dead session for the cwd fallback" {
  reg s1 "$P1" alpha
  kill "$P1"; wait "$P1" 2>/dev/null || true
  run bash "$S" whoami --cwd "$(ws alpha)"
  [ "$status" -eq 1 ]
}

@test "list shows live sessions oldest first; --json is valid" {
  reg s1 "$P1" alpha; reg s2 "$P2" beta
  run bash "$S" list
  [ "$(echo "$output" | wc -l | tr -d ' ')" = 2 ]
  [[ "$(echo "$output" | head -1)" == alpha* ]]
  run bash "$S" list --json
  [ "$(echo "$output" | jq length)" = 2 ]
}

@test "register and touch fail open: corrupt records, unwritable registry, bad pid, no jq output" {
  mkdir -p "$REG"; echo 'not json' > "$REG/bad.json"
  run reg s1 "$P1" alpha
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$S" touch --session s1 --pid "$P1" </dev/null
  [ "$status" -eq 0 ]
  run bash "$S" register --session s2 --pid notanumber --cwd "$(ws alpha)" </dev/null
  [ "$status" -eq 0 ]; [ -z "$output" ]
  CCXP_SESSIONS_DIR=/proc/nope/x run bash "$S" register --session s3 --pid "$P1" </dev/null
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash -c "CLAUDE_CONFIG_DIR= HOME= bash '$S' touch --session x </dev/null"
  [ "$status" -eq 0 ]
}

@test "a stale registry lock is broken and does not block register" {
  mkdir -p "$REG"; echo 999999 > "$REG/.lock"; touch -t 200001010000 "$REG/.lock"
  reg s1 "$P1" alpha
  [ -f "$REG/s1.json" ]
}

@test "register never touches paths outside the registry directory" {
  reg s1 "$P1" alpha
  [ "$(find "$CLAUDE_CONFIG_DIR" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 1 ]
  [ -z "$(find "$HOME" -type f)" ]
}

@test "hooks.json: register on SessionStart, touch on UserPromptSubmit and Stop, 5 s timeout, executable" {
  H="$REPO_ROOT/hooks/hooks.json"
  [ -x "$S" ]
  jq -e '[.hooks.SessionStart[] | select(.matcher == "startup|resume|clear") | .hooks[] | select(.command | endswith("_session/session.sh\" register")) | .timeout == 5] == [true]' "$H"
  jq -e '[.hooks.UserPromptSubmit[].hooks[] | select(.command | endswith("_session/session.sh\" touch")) | .timeout == 5] == [true]' "$H"
  jq -e '[.hooks.Stop[].hooks[] | select(.command | endswith("_session/session.sh\" touch")) | (.timeout == 5 and (.async // false) == false)] == [true]' "$H"
}

@test "the registry hook entries are silent and exit 0 under a harness-style invocation" {
  export CLAUDE_PLUGIN_ROOT="$REPO_ROOT"
  cmd="$(jq -r '[.hooks.SessionStart[].hooks[] | select(.command | contains("session.sh"))][0].command' "$REPO_ROOT/hooks/hooks.json")"
  run bash -c "printf '%s' '{\"session_id\":\"h1\",\"cwd\":\"$(ws alpha)\"}' | CCXP_SESSION_PID=$P1 sh -c '$cmd'"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ -f "$REG/h1.json" ]
}

@test "a newline in a cwd cannot make sweep delete a path outside the registry" {
  victim="$BATS_TEST_TMPDIR/victim"; echo keep > "$victim"
  nl="$BATS_TEST_TMPDIR/ws/evil"$'\n'"$victim"; mkdir -p "$nl"
  bash "$S" register --session e1 --pid "$P1" --cwd "$nl" </dev/null
  kill "$P1"; wait "$P1" 2>/dev/null || true
  jq '.last_seen_ts = 1' "$REG/e1.json" > "$REG/e1.tmp" && mv "$REG/e1.tmp" "$REG/e1.json"
  reg s2 "$P2" beta
  bash "$S" sweep
  [ -f "$victim" ]
  [ ! -f "$REG/e1.json" ]
}

@test "touch without a claude ancestor keeps the recorded live pid" {
  reg s1 "$P1" alpha
  # the test may itself run under a claude process, so stub the ancestry lookup
  run bash -c ". '$S'; session_claude_pid() { :; }; SESS_ID=s1 SESS_PID='' SESS_CWD='' session_touch" </dev/null
  [ "$status" -eq 0 ]
  [ "$(field s1 pid)" = "$P1" ]
}
