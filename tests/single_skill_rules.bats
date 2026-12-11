#!/usr/bin/env bats
# Tests for retro/scripts/single-skill-rules.sh (T20261211-215788):
# report-only audit of imperative rules that live in exactly one SKILL.md.

bats_require_minimum_version 1.5.0
load test_helper
SCRIPT="$REPO_ROOT/retro/scripts/single-skill-rules.sh"
RULE='Never reuse another session clone because concurrent sessions corrupt checkout state silently.'

mk() { mkdir -p "$BATS_TEST_TMPDIR/r/$1"; cat > "$BATS_TEST_TMPDIR/r/$1/SKILL.md"; }
audit() { run --separate-stderr bash "$SCRIPT" --repo-root "$BATS_TEST_TMPDIR/r"; }

setup() { mkdir -p "$BATS_TEST_TMPDIR/r/dev"; }

@test "reports a binding rule that lives in exactly one skill" {
  printf -- '---\nname: alpha\n---\n- %s\n' "$RULE" | mk alpha
  audit
  [ "$status" -eq 0 ]
  [[ "$output" == *"alpha/SKILL.md:4"* ]]
  [[ "$stderr" == *"candidates: 1"* ]]
}

@test "silent when a second skill carries the same rule" {
  printf -- '- %s\n' "$RULE" | mk alpha
  printf -- '- %s\n' "$RULE" | mk beta
  audit
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [[ "$stderr" == *"candidates: 0"* ]]
}

@test "silent when the conventions layer already states the rule" {
  printf -- '- %s\n' "$RULE" | mk alpha
  printf -- '- %s\n' "$RULE" > "$BATS_TEST_TMPDIR/r/dev/guidelines.md"
  audit
  [ -z "$output" ]
}

@test "silent when the line links the conventions layer" {
  printf -- '- %s See dev/guidelines.md.\n' "$RULE" | mk alpha
  audit
  [ -z "$output" ]
}

@test "ignores code fences and frontmatter" {
  printf -- '---\ndescription: %s\n---\n```\n%s\n```\n' "$RULE" "$RULE" | mk alpha
  audit
  [ -z "$output" ]
}

@test "ignores a non-binding imperative (no scope phrase, one skill only)" {
  printf -- '- Never delete the temporary scratch directory because the build still needs it afterwards.\n' | mk alpha
  audit
  [ -z "$output" ]
}

@test "usage error exits 2" {
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" --repo-root /nonexistent-dir-xyz
  [ "$status" -eq 2 ]
}
