#!/usr/bin/env bats
# retro/scripts/journal-sweep.sh — /retro Phase 2b move half. Offline: a temp git
# repo with fake task ids; nothing is pushed or posted.

load test_helper

SWEEP="$REPO_ROOT/retro/scripts/journal-sweep.sh"

setup() {
  R="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$R/dev/TODO" "$R/dev/JOURNAL"
  git -C "$R" init -q -b main
  git_identity "$R"
  task() { printf -- '---\nstatus: %s\n---\n\n# %s\n%s\n' "$2" "$1" "${3:-}" > "$R/dev/TODO/$1.md"; }
  task T20260101-000001-done-closed "Done" $'\n## Closed (2026-11-30)'
  task T20260101-000002-done-noclosed "Done — narration after"
  task T20260101-000003-open "Open"
  task T20260101-000004-wip "In Progress"
  git -C "$R" add -A && git -C "$R" commit -q -m init
}

sweep() { (cd "$R" && run bash "$SWEEP" "$@"; echo "$status" > "$BATS_TEST_TMPDIR/rc"; echo "$output" > "$BATS_TEST_TMPDIR/out"); status=$(cat "$BATS_TEST_TMPDIR/rc"); output=$(cat "$BATS_TEST_TMPDIR/out"); }

@test "moves Done tasks to JOURNAL with closed date, else today's date" {
  sweep --date 2026-12-12
  [ "$status" -eq 0 ]
  [ -f "$R/dev/JOURNAL/2026-11-30-T20260101-000001-done-closed.md" ]
  [ -f "$R/dev/JOURNAL/2026-12-12-T20260101-000002-done-noclosed.md" ]
  [ ! -e "$R/dev/TODO/T20260101-000001-done-closed.md" ]
  [ ! -e "$R/dev/TODO/T20260101-000002-done-noclosed.md" ]
}

@test "leaves non-Done tasks alone" {
  sweep --date 2026-12-12
  [ -f "$R/dev/TODO/T20260101-000003-open.md" ]
  [ -f "$R/dev/TODO/T20260101-000004-wip.md" ]
}

@test "prints one swept line per moved task and switches to the sweep branch" {
  sweep --date 2026-12-12
  [[ "$output" == *$'swept\tT20260101-000001-done-closed\tdev/JOURNAL/2026-11-30-T20260101-000001-done-closed.md'* ]]
  [[ "$output" == *$'swept\tT20260101-000002-done-noclosed\tdev/JOURNAL/2026-12-12-T20260101-000002-done-noclosed.md'* ]]
  [ "$(git -C "$R" branch --show-current)" = "retro/2026-12-12-journal-sweep" ]
}

@test "moves are staged (git mv) so the caller can commit directly" {
  sweep --date 2026-12-12
  run git -C "$R" status --porcelain
  [[ "$output" == *"R  dev/TODO/T20260101-000001-done-closed.md -> dev/JOURNAL/2026-11-30-T20260101-000001-done-closed.md"* ]]
}

@test "zero candidates: no output, no branch, exit 0" {
  rm "$R/dev/TODO/T20260101-000001-done-closed.md" "$R/dev/TODO/T20260101-000002-done-noclosed.md"
  git -C "$R" add -A && git -C "$R" commit -q -m rm
  sweep --date 2026-12-12
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(git -C "$R" branch --show-current)" = "main" ]
}

@test "unknown argument exits 2; outside a work tree exits 3" {
  sweep --bogus
  [ "$status" -eq 2 ]
  run bash -c "cd '$BATS_TEST_TMPDIR' && GIT_CEILING_DIRECTORIES='$BATS_TEST_TMPDIR' bash '$SWEEP'"
  [ "$status" -eq 3 ]
}

@test "takes the swept tasks' queue rows out and stages queue.md (T20261230-324379)" {
  printf '# TODO Queue\n\n- [T20260101-000001](a.md): a\n- [T20260101-000003](c.md): c\n' > "$R/dev/TODO/queue.md"
  git -C "$R" add -A && git -C "$R" commit -q -m queue
  sweep --date 2026-12-12
  [ "$status" -eq 0 ]
  run git -C "$R" show ":dev/TODO/queue.md"
  [[ "$output" != *"T20260101-000001"* ]]
  [[ "$output" == *"T20260101-000003"* ]]
  git -C "$R" diff --quiet -- dev/TODO/queue.md
}
