#!/usr/bin/env bats
# Tests for agent-pairing/scripts/render-rulebook.sh (generic rule book renderer, T20261211-106390).
# Synthetic fixtures and temp files only; the real profile dir is never read or written.

load test_helper

setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  unset CCXP_DECISIONS_FILE
  R="$REPO_ROOT/agent-pairing/scripts/render-rulebook.sh"
  DEC="$BATS_TEST_TMPDIR/rulebook-decisions.json"   # --out notes a checksum beside the log
  cp "$REPO_ROOT/tests/fixtures/rulebook-decisions.json" "$DEC"
  CFG="$REPO_ROOT/tests/fixtures/rulebook-tiers.json"
}

@test "same input twice is byte-identical and has no dates" {
  bash "$R" --decisions "$DEC" --config "$CFG" > "$BATS_TEST_TMPDIR/a.md"
  bash "$R" --decisions "$DEC" --config "$CFG" > "$BATS_TEST_TMPDIR/b.md"
  cmp "$BATS_TEST_TMPDIR/a.md" "$BATS_TEST_TMPDIR/b.md"
  ! grep -Eq '[0-9]{4}-[0-9]{2}-[0-9]{2}' "$BATS_TEST_TMPDIR/a.md"
}

@test "superseded, retired and unreadable entries are excluded" {
  run bash "$R" --decisions "$DEC" --config "$CFG"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Retired rule"* ]]
  [[ "$output" != *"Old rule"* ]]
  [[ "$output" != *"no ref, dropped"* ]]
  [[ "$output" == *"Review before merge"* ]]
}

@test "config sets section order and titles; empty configured tier is omitted" {
  run bash "$R" --decisions "$DEC" --config "$CFG"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "# Example Rule Book" ]
  p=$(printf '%s\n' "$output" | grep -n '^## Process' | cut -d: -f1)
  h=$(printf '%s\n' "$output" | grep -n '^## Hard limits' | cut -d: -f1)
  [ "$p" -lt "$h" ]
  [[ "$output" != *"Unused tier"* ]]
  [[ "$output" == *"How we work."* ]]
}

@test "with a config only configured codes are tiers; others stay in the text, untiered last" {
  run bash "$R" --decisions "$DEC" --config "$CFG"
  [[ "$output" == *"## General"* ]]
  [[ "$output" == *"**d7**: [Z9] Unlisted tier rule"* ]]
  [ "$(printf '%s\n' "$output" | grep -n '^## ' | tail -1 | cut -d: -f2)" = "## General" ]
}

@test "without a config every code found is a tier in byte order, untiered last as Other" {
  run bash "$R" --decisions "$DEC"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep '^## ' | tr '\n' '|')" = "## A1|## B2|## Z9|## Other|" ]
  [[ "$output" == *"# Rule book"* ]]
}

@test "entries sort by ref number; prefix is stripped; empty fields omitted" {
  run bash "$R" --decisions "$DEC"
  a=$(printf '%s\n' "$output" | grep -n '^- \*\*d5\*\*' | cut -d: -f1)
  b=$(printf '%s\n' "$output" | grep -n '^- \*\*d10\*\*' | cut -d: -f1)
  [ "$a" -lt "$b" ]
  [[ "$output" == *"- **d1**: Never push directly to main"* ]]
  [[ "$output" == *'  - Quote: "no direct pushes"'* ]]
  [[ "$output" == *"  - Scope: repo:example-repo"* ]]
  [[ "$output" == *"  - Enforced by: 42"* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Scope:')" -eq 1 ]
}

@test "--scope keeps exact matches only" {
  run bash "$R" --decisions "$DEC" --scope repo:example-repo
  [[ "$output" == *"Never push directly to main"* ]]
  [[ "$output" != *"Prefer small PRs"* ]]
}

@test "empty result renders the header only" {
  run bash "$R" --decisions "$DEC" --scope nope
  [ "$status" -eq 0 ]
  [ "$output" = "# Rule book" ]
}

@test "unknown status reads as active, like the writer" {
  echo '{"schema":1,"decisions":[{"ref":"d1","text":"Odd status rule","status":"weird"}]}' > "$BATS_TEST_TMPDIR/d.json"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json"
  [[ "$output" == *"Odd status rule"* ]]
}

@test "a prefix with nothing after it stays in the text" {
  echo '{"schema":1,"decisions":[{"ref":"d1","text":"[A1]","status":"active"}]}' > "$BATS_TEST_TMPDIR/d.json"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json"
  [[ "$output" == *"- **d1**: [A1]"* ]]
  [[ "$output" == *"## Other"* ]]
}

@test "schema newer than 1, invalid JSON and missing files exit non-zero and write nothing" {
  echo '{"schema":2,"decisions":[]}' > "$BATS_TEST_TMPDIR/s2.json"
  echo 'not json' > "$BATS_TEST_TMPDIR/bad.json"
  out="$BATS_TEST_TMPDIR/out.md"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/s2.json" --out "$out"; [ "$status" -ne 0 ]
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/bad.json" --out "$out"; [ "$status" -ne 0 ]
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/none.json" --out "$out"; [ "$status" -ne 0 ]
  run bash "$R" --decisions "$DEC" --config "$BATS_TEST_TMPDIR/bad.json" --out "$out"; [ "$status" -ne 0 ]
  run bash "$R" --decisions "$DEC" --config "$BATS_TEST_TMPDIR/none.json" --out "$out"; [ "$status" -ne 0 ]
  [ -z "$(ls "$BATS_TEST_TMPDIR" | grep '^out.md')" ]
}

@test "--out writes the same bytes as stdout, atomically, and leaves no temp file" {
  out="$BATS_TEST_TMPDIR/rules.md"
  bash "$R" --decisions "$DEC" --config "$CFG" > "$BATS_TEST_TMPDIR/stdout.md"
  run bash "$R" --decisions "$DEC" --config "$CFG" --out "$out"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  cmp "$out" "$BATS_TEST_TMPDIR/stdout.md"
  [ "$(ls "$BATS_TEST_TMPDIR" | grep -c '^rules.md')" -eq 1 ]
}

@test "default input is CCXP_DECISIONS_FILE, then the profile dir; inputs are not modified" {
  cp "$DEC" "$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
  before=$(cksum < "$CLAUDE_CONFIG_DIR/ccxp-decisions.json")
  run bash "$R"
  [[ "$output" == *"Never push directly to main"* ]]
  echo '{"schema":1,"decisions":[{"ref":"d1","text":"From env file"}]}' > "$BATS_TEST_TMPDIR/e.json"
  CCXP_DECISIONS_FILE="$BATS_TEST_TMPDIR/e.json" run bash "$R"
  [[ "$output" == *"From env file"* ]]
  [ "$before" = "$(cksum < "$CLAUDE_CONFIG_DIR/ccxp-decisions.json")" ]
}

@test "duplicate configured codes: first wins; a code-less tier entry is ignored" {
  echo '{"tiers":[{"code":"A1","title":"First"},{"code":"A1","title":"Dup title"},{"title":"No code"}]}' > "$BATS_TEST_TMPDIR/c.json"
  run bash "$R" --decisions "$DEC" --config "$BATS_TEST_TMPDIR/c.json"
  [[ "$output" == *"## First"* ]]
  [[ "$output" != *"Dup title"* ]]
  [[ "$output" != *"No code"* ]]
}

@test "usage error exits 2; the script ships no company or customer names" {
  run bash "$R" --bogus
  [ "$status" -eq 2 ]
  ! grep -Eiq 'synx|hashdata' "$R" "$DEC" "$CFG"
}

@test "a prefix followed only by spaces stays in the text, never an empty rule" {
  echo '{"schema":1,"decisions":[{"ref":"d1","text":"[A1]   "}]}' > "$BATS_TEST_TMPDIR/d.json"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## Other"* ]]
  [[ "$output" == *"[A1]"* ]]
}

@test "an empty scope reads as global; a ref with a trailing newline is dropped, not fatal" {
  printf '%s' '{"schema":1,"decisions":[{"ref":"d1","text":"Kept rule","scope":""},{"ref":"d2\n","text":"Bad ref"}]}' > "$BATS_TEST_TMPDIR/d.json"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Kept rule"* ]]
  [[ "$output" != *"Bad ref"* ]]
  [[ "$output" != *"Scope:"* ]]
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json" --scope global
  [[ "$output" == *"Kept rule"* ]]
}

@test "--out file is mode 644 and a missing option value is a usage error" {
  out="$BATS_TEST_TMPDIR/m.md"
  bash "$R" --decisions "$DEC" --out "$out"
  [ "$(ls -l "$out" | cut -c1-10)" = "-rw-r--r--" ]
  run bash "$R" --decisions
  [ "$status" -eq 2 ]
}

@test "tier codes are case-sensitive and sort in byte order (T10 before T2)" {
  echo '{"schema":1,"decisions":[{"ref":"d1","text":"[T2] two"},{"ref":"d2","text":"[T10] ten"},{"ref":"d3","text":"[t2] lower"}]}' > "$BATS_TEST_TMPDIR/d.json"
  run bash "$R" --decisions "$BATS_TEST_TMPDIR/d.json"
  [ "$(printf '%s\n' "$output" | grep '^## ' | tr '\n' '|')" = "## T10|## T2|## t2|" ]
}

@test "a rule book changed by hand is copied before it is written again (T20261230-172672)" {
  out="$BATS_TEST_TMPDIR/rb.md"
  printf '# Our rules\n\nWritten by hand.\n' >"$out"
  run bash "$R" --decisions "$DEC" --config "$CFG" --out "$out"
  [ "$status" -eq 0 ]
  copy=("$out".bak-*)
  grep -qxF 'Written by hand.' "${copy[0]}"
  [[ "$output" == *"${copy[0]}"* ]]
  ! grep -qF 'Written by hand.' "$out"
}

@test "writing over its own last rule book makes no copy, and a linked rule book stays a link" {
  cp "$DEC" "$BATS_TEST_TMPDIR/dec.json"
  ln -s real.md "$BATS_TEST_TMPDIR/rb.md"
  bash "$R" --decisions "$BATS_TEST_TMPDIR/dec.json" --config "$CFG" --out "$BATS_TEST_TMPDIR/rb.md"
  jq '.decisions += [{"ref":"d20","text":"A new rule","status":"active"}]' "$DEC" >"$BATS_TEST_TMPDIR/dec.json"
  bash "$R" --decisions "$BATS_TEST_TMPDIR/dec.json" --config "$CFG" --out "$BATS_TEST_TMPDIR/rb.md"
  [ -L "$BATS_TEST_TMPDIR/rb.md" ]
  grep -qF 'A new rule' "$BATS_TEST_TMPDIR/real.md"
  [ "$(ls "$BATS_TEST_TMPDIR" | grep -c 'bak-')" = 0 ]
}

@test "writing a second rule book does not make the first look hand-changed (T20261230-172672)" {
  bash "$R" --decisions "$DEC" --config "$CFG" --out "$BATS_TEST_TMPDIR/team.md"
  bash "$R" --decisions "$DEC" --out "$BATS_TEST_TMPDIR/other.md"
  jq '.decisions += [{"ref":"d20","text":"A new rule","status":"active"}]' "$DEC" >"$BATS_TEST_TMPDIR/new.json"
  cp "$BATS_TEST_TMPDIR/new.json" "$DEC"
  bash "$R" --decisions "$DEC" --config "$CFG" --out "$BATS_TEST_TMPDIR/team.md"
  [ "$(ls "$BATS_TEST_TMPDIR" | grep -c 'bak-')" = 0 ]
}
