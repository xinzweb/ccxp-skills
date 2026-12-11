#!/usr/bin/env bats
# Tests for agent-pairing/scripts/rulebook-path.sh (customer rule book config key, T20261211-414345).
# Config and rule book files are temp files only; the real profile dir is never read or written.

load test_helper

setup() {
  P="$BATS_TEST_TMPDIR/profile"
  REPO="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$P" "$REPO/docs"
  git -C "$REPO" init -q
  export CLAUDE_CONFIG_DIR="$P"
  unset CCXP_RULEBOOK_FILE CCXP_RULEBOOK_BASE
  RB="$REPO_ROOT/agent-pairing/scripts/rulebook-path.sh"
}

@test "unset key prints nothing and exits 0" {
  run bash "$RB"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "unset key leaves the profile dir untouched" {
  bash "$RB"
  [ -z "$(ls -A "$P")" ]
}

@test "env key with an absolute path wins over the config file" {
  echo '{"path":"/from/config.md"}' > "$P/ccxp-rulebook.json"
  CCXP_RULEBOOK_FILE=/abs/rules.md run bash "$RB"
  [ "$status" -eq 0 ]
  [ "$output" = "/abs/rules.md" ]
}

@test "config file absolute path is printed as is" {
  echo '{"path":"/srv/rules.md"}' > "$P/ccxp-rulebook.json"
  run bash "$RB"
  [ "$output" = "/srv/rules.md" ]
}

@test "relative path resolves against CCXP_RULEBOOK_BASE" {
  echo '{"path":"docs/rules.md"}' > "$P/ccxp-rulebook.json"
  CCXP_RULEBOOK_BASE="$BATS_TEST_TMPDIR/base" run bash "$RB"
  [ "$output" = "$BATS_TEST_TMPDIR/base/docs/rules.md" ]
}

@test "relative path resolves against the git top level of the cwd" {
  top=$(git -C "$REPO" rev-parse --show-toplevel)
  CCXP_RULEBOOK_FILE=docs/rules.md run bash -c "cd '$REPO/docs' && bash '$RB'"
  [ "$output" = "$top/docs/rules.md" ]
}

@test "relative path outside a git repo resolves against the cwd" {
  mkdir -p "$BATS_TEST_TMPDIR/plain"
  cwd=$(cd "$BATS_TEST_TMPDIR/plain" && pwd)
  CCXP_RULEBOOK_FILE=r.md GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" run bash -c "cd '$cwd' && bash '$RB'"
  [ "$output" = "$cwd/r.md" ]
}

@test "tilde path expands to HOME" {
  HOME="$BATS_TEST_TMPDIR/home" CCXP_RULEBOOK_FILE="~/rb.md" run bash "$RB"
  [ "$output" = "$BATS_TEST_TMPDIR/home/rb.md" ]
}

@test "malformed JSON, empty path and wrong type print nothing" {
  for body in 'not json' '{"path":""}' '{"path":5}' '[]' '{}'; do
    printf '%s' "$body" > "$P/ccxp-rulebook.json"
    run bash "$RB"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
}

@test "the reader never creates the rule book or the config" {
  CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/new/rules.md" run bash "$RB"
  [ ! -e "$BATS_TEST_TMPDIR/new" ]
  [ ! -e "$P/ccxp-rulebook.json" ]
}
