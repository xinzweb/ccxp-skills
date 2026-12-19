#!/usr/bin/env bats
# SessionStart anchor binding (T20261212-235846; design T20261212-346166 section 4): the CLAUDE_ENV_FILE channel and the /clear
# re-bind. Scratch dirs only; a fake CLAUDE_ENV_FILE, never the real profile.

load test_helper

setup() {
  umask 077
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME"
  unset CCXP_SESSION CCXP_SESSION_PID CCXP_SESSIONS_DIR CCXP_ANCHOR CLAUDE_ENV_FILE
  S="$REPO_ROOT/_session/session.sh"
  REG="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  ENVF="$BATS_TEST_TMPDIR/envfile"
  git init -q "$BATS_TEST_TMPDIR/alpha"
  git -C "$BATS_TEST_TMPDIR/alpha" remote add origin "git@github.com:acme/alpha.git"
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

reg() { bash "$S" register --session "$1" --pid "$2" --cwd "$BATS_TEST_TMPDIR/alpha" </dev/null; }
exported() { ( unset CCXP_SESSION; . "$ENVF"; printf '%s' "${CCXP_SESSION:-}" ); }

@test "bound session: the env file gets export CCXP_SESSION=<anchor>, sourcing it sets the variable" {
  CLAUDE_ENV_FILE="$ENVF" reg s1 "$P1"
  grep -qx 'export CCXP_SESSION=alpha' "$ENVF"
  [ "$(exported)" = alpha ]
}

@test "explicit CCXP_ANCHOR is the exported value" {
  CCXP_ANCHOR=reachy-mini CLAUDE_ENV_FILE="$ENVF" reg s1 "$P1"
  [ "$(exported)" = reachy-mini ]
}

@test "/clear: new session id, same pid keeps the anchor and re-exports it (the last line wins)" {
  CCXP_ANCHOR=pointer CLAUDE_ENV_FILE="$ENVF" reg s1 "$P1"
  CLAUDE_ENV_FILE="$ENVF" reg s2 "$P1"
  [ "$(grep -c '^export CCXP_SESSION=pointer$' "$ENVF")" = 2 ]
  [ "$(exported)" = pointer ]
  [ "$(jq -r .anchor "$REG/s2.json")" = pointer ]
}

@test "refused session: no anchor exported, a stale value is cleared" {
  reg s1 "$P1"
  echo 'export CCXP_SESSION=stale' > "$ENVF"
  run env CLAUDE_ENV_FILE="$ENVF" bash "$S" register --session s2 --pid "$P2" --cwd "$BATS_TEST_TMPDIR/alpha" </dev/null
  [[ "$output" == *"UNANCHORED"* ]]
  [ "$(exported)" = "" ]
}

@test "no CLAUDE_ENV_FILE, or an unwritable one: register still succeeds and writes nothing" {
  run reg s1 "$P1"
  [ "$status" -eq 0 ]; [ ! -e "$ENVF" ]
  CLAUDE_ENV_FILE="$BATS_TEST_TMPDIR/no/such/dir/env" run reg s2 "$P2"
  [ "$status" -eq 0 ]
}

@test "the exported value resolves the session first for whoami and ledger-file" {
  CLAUDE_ENV_FILE="$ENVF" reg s1 "$P1"
  mkdir -p "$REG"; : > "$REG/.isolation"
  v="$(exported)"
  [ "$(CCXP_SESSION="$v" bash "$S" whoami --field anchor)" = alpha ]
  [ "$(CCXP_SESSION="$v" bash "$S" ledger-file)" = "$REG/alpha/ledger.json" ]
}

@test "hooks.json: the register entry also fires on clear" {
  run jq -e '[.hooks.SessionStart[] | select(any(.hooks[]; .command | test("session.sh.* register")))] | length == 1 and (.[0].matcher | test("clear"))' "$REPO_ROOT/hooks/hooks.json"
  [ "$status" -eq 0 ]
}
