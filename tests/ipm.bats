#!/usr/bin/env bats
# Tests for ipm/scripts/ipm-carry.sh (/ipm steps 1 and 1.5). Temp fixtures only.

load test_helper

setup() {
  CARRY="$REPO_ROOT/ipm/scripts/ipm-carry.sh"
  TODO="$BATS_TEST_TMPDIR/TODO"
  JDIR="$BATS_TEST_TMPDIR/JOURNAL"
  mkdir -p "$TODO" "$JDIR"
  export IPM_TODAY=2026-12-14
}

# mk_task <id> <status> <est> [claimed_by]
mk_task() {
  {
    printf -- '---\nstatus: %s\nestimation: %s\n' "$2" "$3"
    [ -n "${4:-}" ] && printf 'claimed_by: %s\n' "$4"
    printf -- '---\n\n# %s: Title of %s\n' "$1" "$1"
  } > "$TODO/$1-slug.md"
}

mk_ipm() {
  cat > "$JDIR/$1-ipm-weekly.md" <<EOT
# Weekly Focus: $1

## Considered but cut

| Task | Reason |
|------|--------|
$2

## Notes
- x
EOT
}

@test "in-progress, review and claimed tasks carry; open and design unclaimed do not" {
  mk_task T20261201-000001 "In Progress" 2
  mk_task T20261201-000002 Review 3
  mk_task T20261201-000003 Design 5 cc1-host:abc
  mk_task T20261201-000004 Design 5
  mk_task T20261201-000005 Open 1
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'carry\tT20261201-000001\tIn Progress\t2\t\tTitle of T20261201-000001'* ]]
  [[ "$output" == *$'carry\tT20261201-000002\tReview\t3'* ]]
  [[ "$output" == *$'carry\tT20261201-000003\tDesign\t5\tcc1-host:abc'* ]]
  [[ "$output" != *T20261201-000004* ]]
  [[ "$output" != *T20261201-000005* ]]
  [[ "$output" == *$'carry-total\t3\t10'* ]]
}

@test "queue.md and non-task files are ignored; empty dir gives a zero total" {
  printf 'T20261201-000009\n' > "$TODO/queue.md"
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [ "$status" -eq 0 ]
  [ "$output" = $'carry-total\t0\t0' ]
}

@test "non-numeric estimation is shown but not summed" {
  mk_task T20261201-000001 "In Progress" "?"
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [[ "$output" == *$'carry-total\t1\t0'* ]]
}

@test "cut rows of the last committed IPM seed candidates with their reason" {
  mk_task T20261201-000001 Design 2
  mk_task T20261201-000002 Open 1
  mk_ipm 2026-12-07 "| [T20261201-000001](https://x/1) — Title | Too big, re-rank |
| [T20261201-000002](https://x/2) — Title | Waiting on a reply |"
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'candidate\tT20261201-000001\tDesign\t2\tToo big, re-rank\tTitle of T20261201-000001'* ]]
  [[ "$output" == *$'candidate\tT20261201-000002\tOpen\t1\tWaiting on a reply'* ]]
}

@test "a cut already carried over, closed, or listed twice is not a candidate" {
  mk_task T20261201-000001 "In Progress" 2
  mk_task T20261201-000002 Open 1
  mk_ipm 2026-12-07 "| T20261201-000001 | carried now |
| T20261201-000003 | task file gone |
| T20261201-000002 | first |
| T20261201-000002 | again |"
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [[ "$output" == *$'carry\tT20261201-000001'* ]]
  [[ "$output" != *candidate*T20261201-000001* ]]
  [[ "$output" != *T20261201-000003* ]]
  [ "$(grep -c 'candidate.*T20261201-000002' <<<"$output")" -eq 1 ]
}

@test "a pre-IPM staging stub is not read as the previous IPM" {
  mk_task T20261201-000001 Open 1
  mk_ipm 2026-12-21 "| T20261201-000001 | from the stub |"
  sed -i.bak '1a\
\
**Status**: Pre-IPM staging' "$JDIR/2026-12-21-ipm-weekly.md"
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [[ "$output" != *candidate* ]]
}

@test "no previous IPM file means no candidates and exit 0" {
  mk_task T20261201-000001 Review 1
  run bash "$CARRY" --todo-dir "$TODO" --journal-dir "$JDIR"
  [ "$status" -eq 0 ]
  [[ "$output" != *candidate* ]]
}

@test "unknown argument exits 2" {
  run bash "$CARRY" --bogus
  [ "$status" -eq 2 ]
}
