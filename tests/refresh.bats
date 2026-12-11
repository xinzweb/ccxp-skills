#!/usr/bin/env bats
# Tests for refresh/scripts/refresh.sh (T20261007-104557): read-only report of
# what changed since an item was last touched, stale citations, skill catalog.

load test_helper
setup() {
  SCRIPT="$REPO_ROOT/refresh/scripts/refresh.sh"
  WORK="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$WORK/dev/TODO" "$WORK/lib" "$WORK/demo"
  git -C "$WORK" init -q
  git_identity "$WORK"
  printf 'one\ntwo\nthree\n' > "$WORK/lib/a.sh"
  printf 'x\n' > "$WORK/lib/b.sh"
  printf 'x\n' > "$WORK/lib/c.sh"
  printf -- '---\nname: demo\ndescription: Use when demoing\n---\n' > "$WORK/demo/SKILL.md"
  cat > "$WORK/dev/TODO/T20260101-111111-thing.md" <<'T'
---
status: Open
---
# T20260101-111111: thing
See `lib/a.sh:2`, lib/b.sh, lib/c.sh:1 and https://example.com/x/y.md plus lib/never.sh.
T
  git -C "$WORK" add -A
  git -C "$WORK" commit -q -m "base"
  # after the task was last touched: edit a.sh, rename b.sh, touch c.sh
  echo four >> "$WORK/lib/a.sh"
  git -C "$WORK" mv lib/b.sh lib/b2.sh
  git -C "$WORK" add -A; git -C "$WORK" commit -q -m "rename b, edit a"
  echo more >> "$WORK/lib/c.sh"
  git -C "$WORK" add -A; git -C "$WORK" commit -q -m "edit c"
}

run_refresh() { run bash "$SCRIPT" --repo-root "$WORK" "$@"; }

@test "task id: prints the four sections with the task-file baseline" {
  run_refresh T20260101-111111
  [ "$status" -eq 0 ]
  for s in SINCE CHANGES STALE SKILLS; do [[ "$output" == *"## $s"* ]]; done
  [[ "$output" == *"baseline: "*"base"* ]]
  [[ "$output" == *"2 commits"* ]]
  [[ "$output" == *"refresh: Use when"* ]]   # catalog comes from the plugin, not the work repo
  [[ "$output" != *"demo: "* ]]
}

@test "stale: drifted line, gone with rename hint, changed; untouched and urls ignored" {
  run_refresh T20260101-111111
  [[ "$output" == *"drifted  lib/a.sh:2"* ]]
  [[ "$output" == *"gone  lib/b.sh (renamed to lib/b2.sh)"* ]]
  [[ "$output" == *"drifted  lib/c.sh:1"* ]]
  [[ "$output" != *"never.sh"* ]]
  [[ "$output" != *"example.com"* ]]
}

@test "changed (no line) when a cited path was touched since the baseline" {
  printf -- '---\nstatus: Open\n---\n# T20260303-333333: other\nCites lib/c.sh only.\n' > "$WORK/dev/TODO/T20260303-333333-other.md"
  git -C "$WORK" add -A; git -C "$WORK" commit -q -m "add other"
  run_refresh T20260303-333333 --since HEAD~3
  [[ "$output" == *"changed  lib/c.sh"* ]]
}

@test "--since ref overrides the baseline" {
  run_refresh T20260101-111111 --since HEAD
  [[ "$output" == *"0 commits"* ]]
  [[ "$output" == *"(from --since HEAD)"* ]]
  [[ "$output" == *"none"* ]]
}

@test "untracked task file: baseline falls back to HEAD with a note" {
  cp "$WORK/dev/TODO/T20260101-111111-thing.md" "$WORK/dev/TODO/T20260202-222222-new.md"
  run_refresh T20260202-222222
  [ "$status" -eq 0 ]
  [[ "$output" == *"no commits yet"* ]]
}

@test "task found in JOURNAL" {
  mkdir -p "$WORK/dev/JOURNAL"
  git -C "$WORK" mv dev/TODO/T20260101-111111-thing.md dev/JOURNAL/2026-01-02-T20260101-111111-thing.md
  git -C "$WORK" commit -q -m "close"
  run_refresh T20260101-111111
  [ "$status" -eq 0 ]
  [[ "$output" == *"dev/JOURNAL/2026-01-02-T20260101-111111-thing.md"* ]]
}

@test "report-only: the task file is unchanged after a run" {
  before="$(git -C "$WORK" status --porcelain; shasum "$WORK"/dev/TODO/*.md)"
  run_refresh T20260101-111111
  after="$(git -C "$WORK" status --porcelain; shasum "$WORK"/dev/TODO/*.md)"
  [ "$before" = "$after" ]
}

@test "PR number via fake gh" {
  cat > "$BATS_TEST_TMPDIR/gh" <<'G'
#!/usr/bin/env bash
[ "$1" = pr ] && echo '{"body":"touches lib/a.sh:2","comments":[{"body":"and lib/b.sh"}],"updatedAt":"2000-01-01T00:00:00Z"}'
G
  use_fake_bin "$BATS_TEST_TMPDIR/gh" gh
  run_refresh 7
  [ "$status" -eq 0 ]
  [[ "$output" == *"(pr)"* ]]
  [[ "$output" == *"drifted  lib/a.sh:2"* ]]
}

@test "issue number via fake gh when pr view fails" {
  cat > "$BATS_TEST_TMPDIR/gh" <<'G'
#!/usr/bin/env bash
[ "$1" = issue ] && echo '{"body":"see lib/b.sh","comments":[],"updatedAt":"2000-01-01T00:00:00Z"}' || exit 1
G
  use_fake_bin "$BATS_TEST_TMPDIR/gh" gh
  run_refresh 9
  [ "$status" -eq 0 ]
  [[ "$output" == *"(issue)"* ]]
  [[ "$output" == *"gone  lib/b.sh"* ]]
}

@test "neither PR nor issue: exit 3" {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/gh"
  use_fake_bin "$BATS_TEST_TMPDIR/gh" gh
  run_refresh 5
  [ "$status" -eq 3 ]
}

@test "usage errors exit 2; unknown task exits 3" {
  run_refresh
  [ "$status" -eq 2 ]
  run_refresh banana
  [ "$status" -eq 2 ]
  run_refresh T20260101-999999
  [ "$status" -eq 3 ]
}

@test "--since with a typo is rejected, not treated as HEAD" {
  run_refresh T20260101-111111 --since nonsense-ref
  [ "$status" -eq 2 ]
}

@test "--since accepts a date" {
  run_refresh T20260101-111111 --since 2000-01-01
  [ "$status" -eq 0 ]
  [[ "$output" == *"2 commits"* ]]
}

@test "--max-changes truncates the commit list" {
  run_refresh T20260101-111111 --since 2000-01-01 --max-changes 1
  [[ "$output" == *"1 more"* ]]
}
