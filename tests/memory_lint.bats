#!/usr/bin/env bats
# memory-to-skill/scripts/memory-lint.sh: caps, verify_by dates, credentials (T20261211-251553).

load test_helper

LINT="$REPO_ROOT/memory-to-skill/scripts/memory-lint.sh"

function setup() {
  M="$BATS_TEST_TMPDIR/mem"; mkdir -p "$M"
  printf -- '- [a](a.md)\n' >"$M/MEMORY.md"
}

mem() { printf -- '---\nname: x\nverify_by: %s\n---\nbody\n' "$2" >"$M/$1.md"; }

@test "clean memory dir passes" {
  mem a 2030-01-01
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok"* ]]
}

@test "memory without verify_by is reported" {
  printf -- '---\nname: x\n---\nbody\n' >"$M/a.md"
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"MISSING a.md"* ]]
}

@test "overdue verify_by is reported, today is not overdue" {
  mem a 2026-12-11
  mem b 2026-12-12
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"OVERDUE a.md"* ]]
  [[ "$output" != *"b.md"* ]]
}

@test "malformed verify_by is reported" {
  mem a soon
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"BADDATE a.md"* ]]
}

@test "memory files over the total line cap are reported" {
  mem a 2030-01-01
  yes line | head -120 >>"$M/a.md"
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"CAP memory files total"* ]]
}

@test "memory files over the byte cap are reported" {
  mem a 2030-01-01
  head -c 6000 /dev/zero | tr '\0' 'x' >>"$M/a.md"
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"CAP memory files total"* ]]
}

@test "credential-looking text is flagged and never echoed" {
  mem a 2030-01-01
  tok="ghp_$(printf 'A%.0s' $(seq 1 30))"
  printf 'token %s\n' "$tok" >>"$M/a.md"
  run bash "$LINT" --memory-dir "$M" --today 2026-12-12
  [ "$status" -eq 1 ]
  [[ "$output" == *"SECRET a.md:6"* ]]
  [[ "$output" != *"$tok"* ]]
}

@test "repo-root caps: oversized CLAUDE.md fails, small one passes" {
  R="$BATS_TEST_TMPDIR/repo"; mkdir -p "$R/.claude" "$R/dev"
  yes x | head -10 >"$R/.claude/CLAUDE.md"
  run bash "$LINT" --no-memory --repo-root "$R"
  [ "$status" -eq 0 ]
  yes x | head -60 >"$R/.claude/CLAUDE.md"
  run bash "$LINT" --no-memory --repo-root "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"CAP .claude/CLAUDE.md"* ]]
}

@test "this repo's own CLAUDE.md and guidelines are within caps" {
  run bash "$LINT" --no-memory --repo-root "$REPO_ROOT"
  [ "$status" -eq 0 ]
}

@test "unknown argument is a usage error" {
  run bash "$LINT" --bogus
  [ "$status" -eq 2 ]
}
