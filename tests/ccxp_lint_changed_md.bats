#!/usr/bin/env bats
# ccxp/scripts/lint-changed-md.sh — the changed-markdown lint guard (ccxp step 1.3b and
# reclaim-sweep-pr.sh). Offline: a temp git repo and a stub _docs/lint-docs.sh that
# records its argv; nothing real is linted, pushed or posted.

load test_helper

LCM="$REPO_ROOT/ccxp/scripts/lint-changed-md.sh"

setup() {
  FAKE="$BATS_TEST_TMPDIR/skills"
  mkdir -p "$FAKE/_docs"
  cat > "$FAKE/_docs/lint-docs.sh" <<'S'
#!/usr/bin/env bash
for a in "$@"; do echo "lint:$a"; done
exit "${STUB_RC:-0}"
S
  R="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$R/dev/TODO" "$R/docs"
  git -C "$R" init -q -b main
  git_identity "$R"
  echo one > "$R/keep.md"
  echo one > "$R/gone.md"
  echo one > "$R/old name.md"
  echo one > "$R/dev/TODO/a.md"
  echo one > "$R/code.sh"
  git -C "$R" add -A && git -C "$R" commit -q -m init
}

lcm() { (cd "$R" && SKILLS_ROOT="$FAKE" run bash "$LCM" "$@"; echo "$status" > "$BATS_TEST_TMPDIR/rc"; echo "$output" > "$BATS_TEST_TMPDIR/out"); status=$(cat "$BATS_TEST_TMPDIR/rc"); output=$(cat "$BATS_TEST_TMPDIR/out"); }

@test "no changes: no output, exit 0" {
  lcm
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "only non-markdown changed: no output, exit 0" {
  echo two >> "$R/code.sh"
  lcm
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "modified, staged-new and untracked markdown are each passed as an argument" {
  echo two >> "$R/keep.md"
  echo new > "$R/staged.md" && git -C "$R" add staged.md
  echo new > "$R/untracked.md"
  lcm
  [ "$status" -eq 0 ]
  [[ "$output" == *"lint:keep.md"* ]]
  [[ "$output" == *"lint:staged.md"* ]]
  [[ "$output" == *"lint:untracked.md"* ]]
}

@test "a new markdown file inside a new directory is linted" {
  mkdir -p "$R/newdir/sub"
  echo new > "$R/newdir/sub/deep.md"
  lcm
  [ "$status" -eq 0 ]
  [ "$output" = "lint:newdir/sub/deep.md" ]
}

@test "a deleted markdown file is skipped" {
  rm "$R/gone.md"
  echo two >> "$R/keep.md"
  lcm
  [ "$status" -eq 0 ]
  [[ "$output" == *"lint:keep.md"* ]]
  [[ "$output" != *"gone.md"* ]]
}

@test "a staged delete is skipped too" {
  git -C "$R" rm -q gone.md
  lcm
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a rename lints the new path only" {
  git -C "$R" mv keep.md renamed.md
  lcm
  [ "$status" -eq 0 ]
  [ "$output" = "lint:renamed.md" ]
}

@test "a rename out of markdown lints nothing" {
  git -C "$R" mv keep.md keep.txt
  lcm
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a name with a space is one argument, unquoted" {
  echo two >> "$R/old name.md"
  lcm
  [ "$status" -eq 0 ]
  [ "$output" = "lint:old name.md" ]
}

@test "files go to one lint-docs run, one argv entry each" {
  echo two >> "$R/keep.md"
  echo two >> "$R/old name.md"
  echo new > "$R/third.md"
  lcm
  [ "$(grep -c '^lint:' <<<"$output")" -eq 3 ]
}

@test "-- pathspec narrows the scan" {
  echo two >> "$R/keep.md"
  echo two >> "$R/dev/TODO/a.md"
  lcm -- 'dev/TODO/*.md'
  [ "$status" -eq 0 ]
  [ "$output" = "lint:dev/TODO/a.md" ]
}

@test "lint failure prints a warning and still exits 0" {
  echo two >> "$R/keep.md"
  (cd "$R" && STUB_RC=1 SKILLS_ROOT="$FAKE" bash "$LCM" >"$BATS_TEST_TMPDIR/o" 2>"$BATS_TEST_TMPDIR/e"); rc=$?
  [ "$rc" -eq 0 ]
  grep -q '^::warning::lint-docs' "$BATS_TEST_TMPDIR/e"
  ! grep -q 'warning' "$BATS_TEST_TMPDIR/o"
}

@test "lint-docs output stays off stdout" {
  echo two >> "$R/keep.md"
  (cd "$R" && SKILLS_ROOT="$FAKE" bash "$LCM" >"$BATS_TEST_TMPDIR/o" 2>/dev/null)
  [ ! -s "$BATS_TEST_TMPDIR/o" ]
}

@test "outside a git work tree exits 3" {
  d="$BATS_TEST_TMPDIR/plain"; mkdir -p "$d"
  run bash -c "cd '$d' && GIT_CEILING_DIRECTORIES='$BATS_TEST_TMPDIR' SKILLS_ROOT='$FAKE' bash '$LCM'"
  [ "$status" -eq 3 ]
}

@test "unknown argument exits 2" {
  lcm --bogus
  [ "$status" -eq 2 ]
}
