#!/usr/bin/env bats
# reads-task-notes: scans the whole tree, so CI runs it on task-note PRs too (tests.yml notes-tests)
# Guard (T20261230-296451): our copy of turnstile-spin was removed. Turnstile setup is a dependency
# on `cloudflare:turnstile-spin` from Cloudflare's official plugin, and it is said where people meet
# it. A removal note may name the old skill on a line that also says "was removed".

load test_helper

setup() { REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"; cd "$REPO_ROOT"; }

@test "we ship no turnstile-spin skill of our own" {
  [ ! -e turnstile-spin ]
  run git grep -lE '^name:[[:space:]]*turnstile-spin[[:space:]]*$' -- '*SKILL.md'
  [ -z "$output" ] || { echo "$output"; false; }
}

@test "no skill, README line or router names a bare turnstile-spin (history and removal notes aside)" {
  # bare or under our own plugin's prefix; git grep: 0 = hits, 1 = none, more = it could not look
  run git grep -nIE '(^|[^:]|ccxp-skills:)turnstile-spin' -- . ':!dev/TODO' ':!dev/PARKING' ':!dev/JOURNAL' ':!dev/quality' ':!tests/turnstile_dependency.bats'
  [ "$status" -le 1 ] || { echo "$output"; false; }
  hits=$(grep -v 'was removed' <<<"$output" || true)
  [ -z "$hits" ] || { echo "$hits"; false; }
}

@test "README and the cloudflare skill name the plugin skill and how to install the plugin" {
  local f
  for f in README.md cloudflare/SKILL.md; do
    grep -qF 'cloudflare:turnstile-spin' "$f" || { echo "$f: no cloudflare:turnstile-spin"; false; }
    grep -qxF '/plugin marketplace add cloudflare/skills' "$f" || { echo "$f: no marketplace command"; false; }
    grep -qxF '/plugin install cloudflare@cloudflare' "$f" || { echo "$f: no install command"; false; }
  done
}
