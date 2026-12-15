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

# --- ipm/scripts/ipm-cut.sh (/ipm step 5 cut handling) ------------------------

# mk_cut_task <id> <scheduled|-> : task file with a title; "-" leaves out `scheduled:`
mk_cut_task() {
  {
    printf -- '---\nstatus: Design\nestimation: 2\n'
    [ "$2" = "-" ] || printf 'scheduled: %s\n' "$2"
    printf 'description: d\n---\n\n# %s: Title of %s\n\nBody.\n' "$1" "$1"
  } > "$TODO/$1-slug.md"
}

@test "cut: scheduled advances to next Monday, stub is created, section pre-appended" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  run bash "$CUT" --scheduled 2026-12-14 --today 2026-12-15 --todo-dir "$TODO" --journal-dir "$JDIR" \
    --cut T20261201-000001 "Too big, re-rank"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'next-monday\t2026-12-21'* ]]
  [[ "$output" == *$'stub\t'*$'2026-12-21-ipm-weekly.md\tcreated'* ]]
  [[ "$output" == *$'advance\tT20261201-000001\t2026-12-14\t2026-12-21\tset'* ]]
  [[ "$output" == *$'resurface\tT20261201-000001\tadded'* ]]
  grep -q '^scheduled: 2026-12-21$' "$TODO/T20261201-000001-slug.md"
  stub="$JDIR/2026-12-21-ipm-weekly.md"
  grep -q '^# Weekly Focus: 2026-12-21 (Mon) → 2026-12-25 (Fri)$' "$stub"
  grep -q '^\*\*Status\*\*: Pre-IPM staging' "$stub"
  grep -q '^## Candidates$' "$stub"
  grep -q '^### Re-surfaced 2026-12-15 (cut at IPM)$' "$stub"
  grep -q '^- Task: T20261201-000001 — Title of T20261201-000001$' "$stub"
  grep -q 'Too big, re-rank' "$stub"
}

@test "cut: the stub still reads as staging (not selected as a committed IPM)" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  bash "$CUT" --scheduled 2026-12-14 --todo-dir "$TODO" --journal-dir "$JDIR" --cut T20261201-000001 "r"
  # IPM_TODAY is past the stub's date, so only the Status marker can exclude it
  run env IPM_TODAY=2027-01-04 bash -c "source '$REPO_ROOT/_ipm/current.sh'; _ipm_current '$JDIR'"
  [ -z "$output" ]
  sed -i.bak '/Pre-IPM staging/d' "$JDIR/2026-12-21-ipm-weekly.md"
  run env IPM_TODAY=2027-01-04 bash -c "source '$REPO_ROOT/_ipm/current.sh'; _ipm_current '$JDIR'"
  [[ "$output" == *2026-12-21-ipm-weekly.md ]]
}

@test "cut: scheduled is forward-only (later kept, missing added, empty filled)" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2027-01-04
  mk_cut_task T20261201-000002 -
  mk_cut_task T20261201-000003 ""
  run bash "$CUT" --scheduled 2026-12-14 --todo-dir "$TODO" --journal-dir "$JDIR" \
    --cut T20261201-000001 a --cut T20261201-000002 b --cut T20261201-000003 c
  [ "$status" -eq 0 ]
  [[ "$output" == *$'advance\tT20261201-000001\t2027-01-04\t2027-01-04\tkept'* ]]
  [[ "$output" == *$'advance\tT20261201-000002\t\t2026-12-21\tset'* ]]
  [[ "$output" == *$'advance\tT20261201-000003\t\t2026-12-21\tset'* ]]
  grep -q '^scheduled: 2027-01-04$' "$TODO/T20261201-000001-slug.md"
  grep -q '^scheduled: 2026-12-21$' "$TODO/T20261201-000002-slug.md"
  grep -q '^scheduled: 2026-12-21$' "$TODO/T20261201-000003-slug.md"
  [ "$(grep -c '^scheduled:' "$TODO/T20261201-000002-slug.md")" -eq 1 ]
  # the edit stays inside the frontmatter and leaves the body alone
  [ "$(sed -n 1p "$TODO/T20261201-000002-slug.md")" = "---" ]
  grep -q '^Body\.$' "$TODO/T20261201-000002-slug.md"
  [ "$(grep -c '^---$' "$TODO/T20261201-000002-slug.md")" -eq 2 ]
}

@test "cut: an existing stub keeps its staged candidates; new cuts land inside ## Candidates" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  printf '# Weekly Focus: 2026-12-21 (Mon) → 2026-12-25 (Fri)\n\n**Status**: Pre-IPM staging\n\n## Candidates\n\n### T20261201-000009 — staged earlier\n\n- Why this iteration: nominated\n\n## Notes\n\n- n\n' > "$JDIR/2026-12-21-ipm-weekly.md"
  run bash "$CUT" --scheduled 2026-12-14 --today 2026-12-15 --todo-dir "$TODO" --journal-dir "$JDIR" \
    --cut T20261201-000001 "waiting"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'stub\t'*$'\texisting'* ]]
  stub="$JDIR/2026-12-21-ipm-weekly.md"
  grep -q 'staged earlier' "$stub"
  grep -q 'nominated' "$stub"
  # order: staged entry, then the re-surfaced one, then ## Notes
  a=$(grep -n 'staged earlier' "$stub" | cut -d: -f1)
  b=$(grep -n 'Re-surfaced' "$stub" | cut -d: -f1)
  n=$(grep -n '^## Notes' "$stub" | cut -d: -f1)
  [ "$a" -lt "$b" ]
  [ "$b" -lt "$n" ]
  # no doubled blank lines (markdownlint MD012)
  [ "$(cat -s "$stub" | wc -l)" -eq "$(wc -l < "$stub")" ]
}

@test "cut: a stub with no ## Candidates section gets one" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  printf '# Weekly Focus: x\n\n**Status**: Pre-IPM staging\n' > "$JDIR/2026-12-21-ipm-weekly.md"
  run bash "$CUT" --scheduled 2026-12-14 --todo-dir "$TODO" --journal-dir "$JDIR" --cut T20261201-000001 "r"
  [ "$status" -eq 0 ]
  grep -q '^## Candidates$' "$JDIR/2026-12-21-ipm-weekly.md"
  grep -q 'Re-surfaced' "$JDIR/2026-12-21-ipm-weekly.md"
}

@test "cut: running twice is idempotent (no duplicate section, same files)" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  args=(--scheduled 2026-12-14 --today 2026-12-15 --todo-dir "$TODO" --journal-dir "$JDIR" --cut T20261201-000001 "r")
  bash "$CUT" "${args[@]}"
  cp "$JDIR/2026-12-21-ipm-weekly.md" "$BATS_TEST_TMPDIR/stub.1"
  cp "$TODO/T20261201-000001-slug.md" "$BATS_TEST_TMPDIR/task.1"
  run bash "$CUT" "${args[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'advance\tT20261201-000001\t2026-12-21\t2026-12-21\tkept'* ]]
  [[ "$output" == *$'resurface\tT20261201-000001\talready'* ]]
  cmp "$JDIR/2026-12-21-ipm-weekly.md" "$BATS_TEST_TMPDIR/stub.1"
  cmp "$TODO/T20261201-000001-slug.md" "$BATS_TEST_TMPDIR/task.1"
}

@test "cut: several cuts each get a sub-section; an unknown task is reported and exits 3" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  mk_cut_task T20261201-000001 2026-12-14
  mk_cut_task T20261201-000002 2026-12-14
  run bash "$CUT" --scheduled 2026-12-14 --todo-dir "$TODO" --journal-dir "$JDIR" \
    --cut T20261201-000001 a --cut T20261201-999999 b --cut T20261201-000002 c
  [ "$status" -eq 3 ]
  [[ "$output" == *$'missing\tT20261201-999999'* ]]
  [ "$(grep -c '^### Re-surfaced' "$JDIR/2026-12-21-ipm-weekly.md")" -eq 2 ]
  grep -q '^scheduled: 2026-12-21$' "$TODO/T20261201-000002-slug.md"
}

@test "cut: month and year rollover, no cuts prints only the date" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  run bash "$CUT" --scheduled 2026-12-28 --todo-dir "$TODO" --journal-dir "$JDIR"
  [ "$status" -eq 0 ]
  [ "$output" = $'next-monday\t2027-01-04' ]
  [ -z "$(ls "$JDIR")" ]
}

@test "cut: usage errors exit 2" {
  CUT="$REPO_ROOT/ipm/scripts/ipm-cut.sh"
  run bash "$CUT" --todo-dir "$TODO"
  [ "$status" -eq 2 ]
  run bash "$CUT" --scheduled 12/14/2026
  [ "$status" -eq 2 ]
  run bash "$CUT" --scheduled 2026-12-14 --cut notanid why
  [ "$status" -eq 2 ]
  run bash "$CUT" --scheduled 2026-12-14 --bogus
  [ "$status" -eq 2 ]
  run bash "$CUT" --scheduled
  [ "$status" -eq 2 ]
  run bash "$CUT" --scheduled 2026-13-45
  [ "$status" -eq 2 ]
  run bash "$CUT" --help
  [ "$status" -eq 0 ]
  [[ "$output" != *pipefail* ]]
}
