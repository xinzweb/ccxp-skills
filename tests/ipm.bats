#!/usr/bin/env bats
# reads-task-notes: scans the whole tree or a task note, so CI runs it on task-note PRs too (tests.yml notes-tests)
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

# --- ipm/scripts/ipm-weekly.sh (/ipm step 0 Monday, step 5 skeleton and stamping) ---

# wk_setup [remote]: a fixture repo (origin set, so taskid-mdlink resolves a slug), a gh stub
# that answers every issue search with #77 (an empty GH_ANSWER finds nothing), and the paths.
wk_setup() {
  WEEKLY="$REPO_ROOT/ipm/scripts/ipm-weekly.sh"
  FXR="$BATS_TEST_TMPDIR/fxrepo-$RANDOM"
  mkdir -p "$FXR/bin"
  git -C "$FXR" init -q .
  git -C "$FXR" remote add origin "${1:-git@github.com:acme/demo.git}"
  printf '#!/bin/sh\n[ -z "${GH_ANSWER-77}" ] || echo "${GH_ANSWER-77}"\n' > "$FXR/bin/gh"
  chmod +x "$FXR/bin/gh"
  export TASKID_GH="$FXR/bin/gh"
  cd "$FXR"
}

# mk_wk_task <id> <status> <est> <scheduled|-> [deadline] [title]
mk_wk_task() {
  {
    printf -- '---\nstatus: %s\nestimation: %s\n' "$2" "$3"
    [ "$4" = "-" ] || printf 'scheduled: %s\n' "$4"
    [ -z "${5:-}" ] || printf 'deadline: %s\n' "$5"
    printf -- 'description: d\n---\n\n# %s: %s\n\nBody.\n' "$1" "${6:-Title of $1}"
  } > "$TODO/$1-slug.md"
}

wk() { run bash "$WEEKLY" render --todo-dir "$TODO" --journal-dir "$JDIR" --queue "$TODO/queue.md" "$@"; }

# aside <file>: move a file out of the way (tests never delete)
aside() { mv "$1" "$BATS_TEST_TMPDIR/aside-$RANDOM"; }

@test "weekly: monday prints the Monday on or before the date" {
  WEEKLY="$REPO_ROOT/ipm/scripts/ipm-weekly.sh"
  run bash "$WEEKLY" monday 2026-12-14
  [ "$output" = 2026-12-14 ]
  run bash "$WEEKLY" monday 2026-12-17
  [ "$output" = 2026-12-14 ]
  run bash "$WEEKLY" monday 2026-12-20
  [ "$output" = 2026-12-14 ]
  run bash "$WEEKLY" monday 2027-01-01
  [ "$output" = 2026-12-28 ]
  run env TODAY=2026-12-11 bash "$WEEKLY" monday
  [ "$output" = 2026-12-07 ]
  run bash "$WEEKLY" monday 2026-02-31
  [ "$status" -eq 2 ]
}

@test "weekly: cold render writes the committed table in queue.md order with linked tasks" {
  wk_setup
  mk_wk_task T20261201-000001 "In Progress" 2 2026-12-07
  mk_wk_task T20261201-000002 Open 1 2026-12-14 2026-12-30
  printf '# Queue\n\n- [T20261201-000002](x): b\n- [T20261201-000001](x): a\n' > "$TODO/queue.md"
  wk --scheduled 2026-12-14 --duration "unattended" \
    --commit T20261201-000001 "Carry-over" --commit T20261201-000002 "New pick"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'weekly\t'*$'2026-12-14-ipm-weekly.md\tcreated'* ]]
  f="$JDIR/2026-12-14-ipm-weekly.md"
  grep -q '^# Weekly Focus: 2026-12-14 (Mon) → 2026-12-18 (Fri)$' "$f"
  grep -q '^\*\*Scheduled\*\*: 2026-12-14$' "$f"
  grep -q '^\*\*IPM duration\*\*: unattended$' "$f"
  grep -qF '| 1 | [T20261201-000002](https://github.com/acme/demo/issues/77) — Title of T20261201-000002 | Open | 1 | 2026-12-30 | New pick |' "$f"
  grep -qF '| 2 | [T20261201-000001](https://github.com/acme/demo/issues/77) — Title of T20261201-000001 | In Progress | 2 | — | Carry-over |' "$f"
  ! grep -q 'Pre-IPM staging' "$f"
}

@test "weekly: sections and table headers match the committed 2026-12-07 week" {
  real="$REPO_ROOT/dev/JOURNAL/2026-12-07-ipm-weekly.md"
  [ -f "$real" ] || skip "reference week was compacted"
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 "x"
  [ "$status" -eq 0 ]
  new="$JDIR/2026-12-14-ipm-weekly.md"
  [ "$(grep -E '^(## |\| # |\| Task |\|---)' "$real")" = "$(grep -E '^(## |\| # |\| Task |\|---)' "$new")" ]
  [ "$(grep -E '^(\*\*Scheduled|\*One list)' "$real" | cut -c1-12)" = "$(grep -E '^(\*\*Scheduled|\*One list)' "$new" | cut -c1-12)" ]
  [ "$(sed -n 1p "$real" | cut -c1-16)" = "$(sed -n 1p "$new" | cut -c1-16)" ]
}

@test "weekly: unlisted tasks go last in the order given; no commits gives a (none) row" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Open 1 -
  mk_wk_task T20261201-000003 Open 1 -
  printf -- '- [T20261201-000003](x): c\n' > "$TODO/queue.md"
  wk --scheduled 2026-12-14 --commit T20261201-000002 a --commit T20261201-000001 b --commit T20261201-000003 c
  rows="$(grep -E '^\| [0-9] \|' "$JDIR/2026-12-14-ipm-weekly.md" | grep -oE 'T20261201-00000[0-9]\]' | tr -d ']\n')"
  [ "$rows" = T20261201-000003T20261201-000002T20261201-000001 ]
  aside "$JDIR/2026-12-14-ipm-weekly.md"
  wk --scheduled 2026-12-14
  [ "$status" -eq 0 ]
  grep -qF '| (none) | | | | | |' "$JDIR/2026-12-14-ipm-weekly.md"
}

@test "weekly: a pipe in a title or a why is escaped, not a cell break" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 - "" "Left | right"
  wk --scheduled 2026-12-14 --commit T20261201-000001 "a | b"
  grep -qF -- '— Left \| right | Open | 1 | — | a \| b |' "$JDIR/2026-12-14-ipm-weekly.md"
}

@test "weekly: an SSH host alias remote still gives a clickable issue or search link" {
  wk_setup git@github-work:acme/demo.git
  # the alias is one only because ssh says so (T20261230-324379)
  printf '#!/bin/sh\necho "hostname github.com"\n' > "$FXR/bin/ssh"; chmod +x "$FXR/bin/ssh"
  export CCXP_SSH="$FXR/bin/ssh"
  mk_wk_task T20261201-000001 Open 1 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 x
  f="$JDIR/2026-12-14-ipm-weekly.md"
  grep -qF '](https://github.com/acme/demo/issues/77)' "$f"
  ! grep -q 'git@' "$f"
  aside "$f"
  GH_ANSWER= wk --scheduled 2026-12-14 --commit T20261201-000001 x
  grep -qF '](https://github.com/search?q=repo:acme/demo+T20261201-000001&type=code)' "$f"
  ! grep -q 'git@' "$f"
}

@test "weekly: https and ssh:// remotes give the same slug" {
  for remote in https://github.com/acme/demo.git ssh://git@github.com/acme/demo ssh://git@github.com:22/acme/demo.git/; do
    wk_setup "$remote"
    mk_wk_task T20261201-000001 Open 1 -
    wk --scheduled 2026-12-14 --commit T20261201-000001 x
    grep -qF '](https://github.com/acme/demo/issues/77)' "$JDIR/2026-12-14-ipm-weekly.md"
    aside "$JDIR/2026-12-14-ipm-weekly.md"
  done
}

@test "weekly: a remote that is not GitHub renders with bare task ids, never a github.com link" {
  wk_setup ssh://git@host.example:22/acme/demo.git
  mk_wk_task T20261201-000001 Open 1 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 x
  [ "$status" -eq 0 ]
  f="$JDIR/2026-12-14-ipm-weekly.md"
  grep -qF 'T20261201-000001' "$f"
  ! grep -q 'github.com' "$f"
}

@test "weekly: a staging stub is revised in place, candidates kept, marker dropped" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 2026-12-14
  mk_wk_task T20261201-000002 Design 2 2026-12-21
  bash "$REPO_ROOT/ipm/scripts/ipm-cut.sh" --scheduled 2026-12-14 --today 2026-12-15 \
    --todo-dir "$TODO" --journal-dir "$JDIR" --cut T20261201-000002 "Too big"
  stub="$JDIR/2026-12-21-ipm-weekly.md"
  printf '\n- Staged by /task stage: T20261201-000009 — keep me\n' >> "$stub"
  grep -q 'Pre-IPM staging' "$stub"
  wk --scheduled 2026-12-21 --commit T20261201-000002 "Accepted"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'2026-12-21-ipm-weekly.md\trevised'* ]]
  ! grep -q 'Pre-IPM staging' "$stub"
  grep -q '^\*\*Scheduled\*\*: 2026-12-21$' "$stub"
  grep -q '^## Candidates$' "$stub"
  grep -q '^### Re-surfaced 2026-12-15 (cut at IPM)$' "$stub"
  grep -q 'keep me' "$stub"
  grep -q '^## Committed this iteration$' "$stub"
  grep -q '^## Mid-week additions' "$stub"
  grep -q '^## Notes$' "$stub"
  [ "$(grep -c '^# ' "$stub")" -eq 1 ]
  [ "$(grep -c '^## Candidates' "$stub")" -eq 1 ]
  # committed table comes before the staged candidates
  [ "$(grep -n '^## Committed' "$stub" | cut -d: -f1)" -lt "$(grep -n '^## Candidates' "$stub" | cut -d: -f1)" ]
  # and the revised file now counts as a committed IPM
  run env IPM_TODAY=2026-12-22 bash -c "source '$REPO_ROOT/_ipm/current.sh'; _ipm_current '$JDIR'"
  [[ "$output" == *2026-12-21-ipm-weekly.md ]]
}

@test "weekly: a committed file is refused unless --replace" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 x
  [ "$status" -eq 0 ]
  cp "$JDIR/2026-12-14-ipm-weekly.md" "$BATS_TEST_TMPDIR/before"
  wk --scheduled 2026-12-14 --commit T20261201-000001 changed
  [ "$status" -eq 4 ]
  cmp "$JDIR/2026-12-14-ipm-weekly.md" "$BATS_TEST_TMPDIR/before"
  wk --scheduled 2026-12-14 --commit T20261201-000001 changed --replace
  [ "$status" -eq 0 ]
  [[ "$output" == *$'replaced'* ]]
  grep -q '| changed |' "$JDIR/2026-12-14-ipm-weekly.md"
}

@test "weekly: scheduled is always overwritten on committed tasks (later, empty, missing)" {
  wk_setup
  mk_wk_task T20261201-000001 "In Progress" 2 2027-01-04
  mk_wk_task T20261201-000002 Open 1 -
  mk_wk_task T20261201-000003 Open 1 2026-12-14
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --commit T20261201-000002 b --commit T20261201-000003 c
  [ "$status" -eq 0 ]
  [[ "$output" == *$'scheduled\tT20261201-000001\t2027-01-04\t2026-12-14\tset'* ]]
  [[ "$output" == *$'scheduled\tT20261201-000002\t\t2026-12-14\tset'* ]]
  [[ "$output" == *$'scheduled\tT20261201-000003\t2026-12-14\t2026-12-14\tsame'* ]]
  for n in 1 2 3; do
    [ "$(grep -c '^scheduled: 2026-12-14$' "$TODO/T20261201-00000$n-slug.md")" -eq 1 ]
    [ "$(sed -n 1p "$TODO/T20261201-00000$n-slug.md")" = --- ]
  done
}

@test "weekly: cut tasks are listed but their files are not touched" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 2026-12-14
  mk_wk_task T20261201-000002 Design 2 2026-12-14
  cp "$TODO/T20261201-000002-slug.md" "$BATS_TEST_TMPDIR/cut-before"
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --cut T20261201-000002 "Too big"
  [ "$status" -eq 0 ]
  cmp "$TODO/T20261201-000002-slug.md" "$BATS_TEST_TMPDIR/cut-before"
  grep -qF -- '— Title of T20261201-000002 | Too big |' "$JDIR/2026-12-14-ipm-weekly.md"
}

@test "weekly: carry-over candidates and notes render when given, the section is omitted otherwise" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Design 2 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 a
  ! grep -q 'Carry-over candidates' "$JDIR/2026-12-14-ipm-weekly.md"
  grep -q '^- (none)$' "$JDIR/2026-12-14-ipm-weekly.md"
  aside "$JDIR/2026-12-14-ipm-weekly.md"
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --prev-ipm 2026-12-07 \
    --candidate T20261201-000002 "Too big" "Committed" --note "first note" --note "second note"
  f="$JDIR/2026-12-14-ipm-weekly.md"
  grep -q '^## Carry-over candidates (deferred at 2026-12-07)$' "$f"
  grep -qF '| Task | Prior cut reason | Disposition this IPM |' "$f"
  grep -qF -- '— Title of T20261201-000002 | Too big | Committed |' "$f"
  grep -q '^- first note$' "$f"
  grep -q '^- second note$' "$f"
}

@test "weekly: a missing task file writes nothing and exits 3" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 2026-12-07
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --commit T20261201-000099 b
  [ "$status" -eq 3 ]
  [[ "$output" == *$'missing\tT20261201-000099'* ]]
  [ -z "$(ls "$JDIR")" ]
  grep -q '^scheduled: 2026-12-07$' "$TODO/T20261201-000001-slug.md"
}

@test "weekly: usage errors exit 2" {
  wk_setup
  run bash "$WEEKLY"
  [ "$status" -eq 2 ]
  run bash "$WEEKLY" bogus
  [ "$status" -eq 2 ]
  wk
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-15
  [ "$status" -eq 2 ]
  [[ "$output" == *Monday* ]]
  wk --scheduled 2026-12-14 --commit notanid why
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-14 --commit T20261201-000001
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-14 --candidate T20261201-000001 a b
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-14 --bogus
  [ "$status" -eq 2 ]
  wk --scheduled
  [ "$status" -eq 2 ]
  run bash "$WEEKLY" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"ipm-weekly.sh render"* ]]
  [[ "$output" != *pipefail* ]]
}

@test "weekly: an empty or tab-bearing why keeps the row intact" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Design 2 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 "" --commit T20261201-000002 $'a\tb'
  [ "$status" -eq 0 ]
  f="$JDIR/2026-12-14-ipm-weekly.md"
  grep -qF -- '— Title of T20261201-000001 | Open | 1 | — | — |' "$f"
  grep -qF -- '— Title of T20261201-000002 | Design | 2 | — | a'$'\t''b |' "$f"
  ! grep -q 'dev/TODO\|/TODO/' "$f"
}

@test "weekly: a repeated id, or one id both committed and cut, exits 2 and writes nothing" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 2026-12-07
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --commit T20261201-000001 b
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --cut T20261201-000001 b
  [ "$status" -eq 2 ]
  wk --scheduled 2026-12-14 --cut T20261201-000001 a --cut T20261201-000001 b
  [ "$status" -eq 2 ]
  [ -z "$(ls "$JDIR")" ]
  grep -q '^scheduled: 2026-12-07$' "$TODO/T20261201-000001-slug.md"
  # a carry-over candidate that is accepted is both a candidate row and a commit row
  wk --scheduled 2026-12-14 --commit T20261201-000001 a --prev-ipm 2026-12-07 --candidate T20261201-000001 old Committed
  [ "$status" -eq 0 ]
}

@test "weekly: only the stub's own marker line makes a file a stub, not a mention in Notes" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  printf '# Weekly Focus: 2026-12-14\n\n## Notes\n\n- Status of the staging: Pre-IPM staging was dropped\n' > "$JDIR/2026-12-14-ipm-weekly.md"
  cp "$JDIR/2026-12-14-ipm-weekly.md" "$BATS_TEST_TMPDIR/committed"
  wk --scheduled 2026-12-14 --commit T20261201-000001 a
  [ "$status" -eq 4 ]
  cmp "$JDIR/2026-12-14-ipm-weekly.md" "$BATS_TEST_TMPDIR/committed"
}

@test "weekly: queue order reads the queue entry, not any mention of the id" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Open 1 -
  printf '# Queue (T20261201-000002 first)\n\n- [T20261201-000001](x): a, blocked by T20261201-000002\n- [T20261201-000002](x): b\n' > "$TODO/queue.md"
  wk --scheduled 2026-12-14 --commit T20261201-000002 a --commit T20261201-000001 b
  rows="$(grep -E '^\| [0-9] \|' "$JDIR/2026-12-14-ipm-weekly.md" | grep -oE 'T20261201-00000[0-9]\]' | tr -d ']\n')"
  [ "$rows" = T20261201-000001T20261201-000002 ]
}

@test "weekly: runs under the system bash 3.2 as well (no associative arrays)" {
  [ -x /bin/bash ] || skip "no /bin/bash"
  wk_setup
  mk_wk_task T20261201-000001 Open 1 2026-12-07
  mk_wk_task T20261201-000002 Design 2 -
  run /bin/bash "$WEEKLY" render --todo-dir "$TODO" --journal-dir "$JDIR" --queue "$TODO/queue.md" --scheduled 2026-12-14 \
    --commit T20261201-000001 a --cut T20261201-000002 b --note n
  [ "$status" -eq 0 ]
  grep -q '^scheduled: 2026-12-14$' "$TODO/T20261201-000001-slug.md"
}

@test "weekly: no origin remote exits 3 instead of writing empty links" {
  wk_setup
  git remote remove origin
  mk_wk_task T20261201-000001 Open 1 2026-12-07
  wk --scheduled 2026-12-14 --commit T20261201-000001 a
  [ "$status" -eq 3 ]
  [ -z "$(ls "$JDIR")" ]
  grep -q '^scheduled: 2026-12-07$' "$TODO/T20261201-000001-slug.md"
}

@test "weekly: a task file without frontmatter is reported, nothing is written" {
  wk_setup
  printf '# T20261201-000001: No frontmatter\n' > "$TODO/T20261201-000001-slug.md"
  wk --scheduled 2026-12-14 --commit T20261201-000001 a
  [ "$status" -eq 3 ]
  [[ "$output" == *$'nofrontmatter\tT20261201-000001'* ]]
  [ -z "$(ls "$JDIR")" ]
}

@test "weekly: a newline in a why or note cannot split a table row" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  wk --scheduled 2026-12-14 --commit T20261201-000001 $'a\nb'
  [ "$status" -eq 0 ]
  grep -qF '| a b |' "$JDIR/2026-12-14-ipm-weekly.md"
}

@test "weekly: queue order ignores a bracketed mention that is not a queue entry" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Open 1 -
  printf -- '- [T20261201-000001](x): a, blocked by [T20261201-000002]\n- [T20261201-000002](x): b\n' > "$TODO/queue.md"
  wk --scheduled 2026-12-14 --commit T20261201-000002 a --commit T20261201-000001 b
  rows="$(grep -E '^\| [0-9] \|' "$JDIR/2026-12-14-ipm-weekly.md" | grep -oE 'T20261201-00000[0-9]\]' | tr -d ']\n')"
  [ "$rows" = T20261201-000001T20261201-000002 ]
}

@test "weekly: queue order reads list entries only, and a marker-only stub still renders" {
  wk_setup
  mk_wk_task T20261201-000001 Open 1 -
  mk_wk_task T20261201-000002 Open 1 -
  printf 'See [T20261201-000002](x) for context.\n\n- [T20261201-000001](x): a\n- [T20261201-000002](x): b\n' > "$TODO/queue.md"
  printf '**Status**: Pre-IPM staging\n' > "$JDIR/2026-12-14-ipm-weekly.md"
  wk --scheduled 2026-12-14 --commit T20261201-000002 a --commit T20261201-000001 b
  [ "$status" -eq 0 ]
  f="$JDIR/2026-12-14-ipm-weekly.md"
  rows="$(grep -E '^\| [0-9] \|' "$f" | grep -oE 'T20261201-00000[0-9]\]' | tr -d ']\n')"
  [ "$rows" = T20261201-000001T20261201-000002 ]
  ! grep -q 'Pre-IPM staging' "$f"
}
