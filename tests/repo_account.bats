#!/usr/bin/env bats
# Tests for agent-pairing/scripts/repo-account.sh: same / other / unknown for a repo's GitHub account
# (the GH_CONFIG_DIR a shell started there would have, compared with this session's). Hermetic: temp
# .envrc chains, direnv stubbed out, no network.

load test_helper
RA="$REPO_ROOT/agent-pairing/scripts/repo-account.sh"

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/org/repo" "$BATS_TEST_TMPDIR/sess"
  unset GH_CONFIG_DIR XDG_CONFIG_HOME
  # keep direnv out of the unit tests
  mkdir -p "$BATS_TEST_TMPDIR/nobin"; printf '#!/bin/sh\nexit 1\n' > "$BATS_TEST_TMPDIR/nobin/direnv"; chmod +x "$BATS_TEST_TMPDIR/nobin/direnv"
  export PATH="$BATS_TEST_TMPDIR/nobin:$PATH"
  REPO="$BATS_TEST_TMPDIR/org/repo"
  cd "$BATS_TEST_TMPDIR/sess"
}

@test "same: target .envrc and the session env name the same dir" {
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-work' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-work" run bash "$RA" "$REPO"
  [ "$status" -eq 0 ]; [ "$output" = "same $HOME/.config/gh-work" ]
}

@test "other: a different directory is another account (even if it might be the same login)" {
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-other' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-work/" run bash "$RA" "$REPO"
  [ "$status" -eq 0 ]; [ "$output" = "other $HOME/.config/gh-other" ]
}

@test "no assignment on either side is the gh default, so same" {
  run bash "$RA" "$REPO"
  [ "$status" -eq 0 ]; [ "$output" = "same $HOME/.config/gh" ]
}

@test "no assignment on the target but a session value is other" {
  GH_CONFIG_DIR="$HOME/.config/gh-work" run bash "$RA" "$REPO"
  [ "$output" = "other $HOME/.config/gh" ]
}

@test "XDG_CONFIG_HOME moves the default" {
  XDG_CONFIG_HOME="$HOME/xdg" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/xdg/gh" ]
}

@test "unknown: a variable or command substitution cannot be resolved" {
  echo 'export GH_CONFIG_DIR=$SOMEWHERE/gh' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$status" -eq 0 ]; [ "$output" = "unknown -" ]
  echo 'export GH_CONFIG_DIR=$(pwd)/gh' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "unknown -" ]
}

@test "unknown: the session's own value cannot be resolved" {
  GH_CONFIG_DIR='$ELSEWHERE/gh' run bash "$RA" "$REPO"
  [ "$output" = "unknown $HOME/.config/gh" ]
}

@test "source_up chain: the parent .envrc counts only through source_up" {
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-up' > "$BATS_TEST_TMPDIR/org/.envrc"
  echo 'source_up' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-up" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-up" ]
  echo '# nothing' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-up" run bash "$RA" "$REPO"
  [ "$output" = "other $HOME/.config/gh" ]
}

@test "the session env wins over the session cwd .envrc" {
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-cwd' > "$BATS_TEST_TMPDIR/sess/.envrc"
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-env' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-env" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-env" ]
}

@test "without a session env the session cwd .envrc is used" {
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-cwd' > "$BATS_TEST_TMPDIR/sess/.envrc"
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-cwd' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-cwd" ]
}

@test "direnv's answer is used when direnv exists" {
  printf '#!/bin/sh\necho "$HOME/.config/gh-direnv"\n' > "$BATS_TEST_TMPDIR/nobin/direnv"
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-envrc' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-direnv" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-direnv" ]
}

@test "~ and quotes and trailing slash are normalised" {
  echo 'export GH_CONFIG_DIR="~/.config/gh-q/"' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-q" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-q" ]
}

@test "usage error on a missing path" {
  run bash "$RA" "$BATS_TEST_TMPDIR/nope"
  [ "$status" -eq 2 ]
}

@test "unknown: a relative path or a ( in the value" {
  echo 'export GH_CONFIG_DIR=relative/gh' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "unknown -" ]
  echo 'export GH_CONFIG_DIR=/x/(y)' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "unknown -" ]
}

@test "an explicit default path equals an unassigned session" {
  echo 'export GH_CONFIG_DIR=~/.config/gh' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh" ]
}

@test "fail closed: an assignment the parse cannot see is unknown, never the default" {
  local body
  for body in 'export FOO=1 GH_CONFIG_DIR=$HOME/.config/gh-x' 'source_env ../other/.envrc' 'dotenv' 'eval "$(cat x)"' 'source_env_if_exists .envrc.local' 'source ./local.sh' '. ./local.sh' 'source_url https://x/y.envrc sha256-abc'; do
    printf '%s\n' "$body" > "$REPO/.envrc"
    run bash "$RA" "$REPO"
    [ "$output" = "unknown -" ] || { echo "body=$body out=$output"; false; }
  done
}

@test "a comment that mentions GH_CONFIG_DIR is not an assignment" {
  printf '# GH_CONFIG_DIR is set by the parent\nsource_up\n' > "$REPO/.envrc"
  echo 'export GH_CONFIG_DIR=$HOME/.config/gh-up' > "$BATS_TEST_TMPDIR/org/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-up" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-up" ]
}

@test "the owner's usual shape: source_up_if_exists, then exports, resolves normally" {
  printf 'source_up_if_exists\nexport CLAUDE_CONFIG_DIR=$HOME/.claude-work\n' > "$REPO/.envrc"
  run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh" ]
  printf 'source_up_if_exists\nexport GH_CONFIG_DIR=$HOME/.config/gh-work\n' > "$REPO/.envrc"
  GH_CONFIG_DIR="$HOME/.config/gh-work" run bash "$RA" "$REPO"
  [ "$output" = "same $HOME/.config/gh-work" ]
}
