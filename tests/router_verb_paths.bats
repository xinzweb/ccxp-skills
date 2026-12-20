#!/usr/bin/env bats
# Verb files live one directory deeper than the old SKILL.md they came from, so a path that was
# relative to the skill directory breaks there (T20261220-277266, found in four reviews).

load test_helper

@test "verb files never run a script by a skill-relative or parent-relative path" {
  run bash -c "grep -nE '(^|[ \`(])bash (\\.\\./|scripts/|\\\$\\(dirname)' '$REPO_ROOT'/*/verbs/*.md '$REPO_ROOT'/support/lifecycle.md"
  [ "$status" -eq 1 ] || { echo "$output"; false; }
}

@test "verb files name a script directory only through <skills-root>" {
  run bash -c "grep -nE '(^|[ \`]|^[ ]*)(\\.\\./)+_[a-z]+/[a-z-]+\\.sh' '$REPO_ROOT'/*/verbs/*.md"
  [ "$status" -eq 1 ] || { echo "$output"; false; }
}
