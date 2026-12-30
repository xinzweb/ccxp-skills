#!/usr/bin/env bats
# /task one (T20261229-187730): task/scripts/todo-one.sh collects the facts the model answers
# "what is the ONE thing" from. Offline, made-up fixture backlog; nothing is written.
load test_helper

ONE="$REPO_ROOT/task/scripts/todo-one.sh"

setup() {
  W="$BATS_TEST_TMPDIR/w"; mkdir -p "$W/dev/TODO"; cd "$W"
  export TODO_QUEUE_DIR="$W" SESSION_TODAY=2026-12-29 CCXP_PEER_MODE=0
  printf '# TODO Queue\n\n' > dev/TODO/queue.md
}

# task <n> <status> [frontmatter lines...]: file T20261229-00000<n>, queued in call order
task() {
  local n="$1" st="$2"; shift 2
  local id="T20261229-00000$n"
  { echo "---"; echo "status: $st"; echo "estimation: 1"; for l in "$@"; do echo "$l"; done; echo "---"; echo; echo "# $id: title $n"; } \
    > "dev/TODO/$id-s.md"
  echo "- [$id]($id-s.md): title $n" >> dev/TODO/queue.md
}
row() { grep -E "^[0-9+]+ \| T20261229-00000$1 " <<<"$output"; }

@test "one row per open task, in queue order, with position, tier, status and title" {
  task 1 Open "tier: 1"
  task 2 "In Progress — note"
  run bash "$ONE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"open: 2"* ]]
  [ "$(row 1)" = "1 | T20261229-000001 | 1 | Open | - | - | - | 0/0 | - | title 1" ]
  [ "$(row 2)" = "2 | T20261229-000002 | 3 | In Progress — note | - | - | - | 0/0 | - | title 2" ]
  [ "$(grep -n 'T20261229-000001 ' <<<"$output" | head -1 | cut -d: -f1)" -lt "$(grep -n 'T20261229-000002 ' <<<"$output" | head -1 | cut -d: -f1)" ]
}

@test "a long status is cut so a row stays on one line" {
  task 1 "Open — $(printf 'x%.0s' $(seq 1 80))"
  run bash "$ONE"
  [ "$(row 1 | cut -d'|' -f4 | wc -c)" -le 45 ]
}

@test "Done, Parked and event tasks are not open" {
  task 1 Open
  task 2 Done
  task 3 Parked
  task 4 Open "type: event" "when: 2026-12-30"
  run bash "$ONE"
  [[ "$output" == *"open: 1"* ]]
  [ -z "$(row 2)" ]; [ -z "$(row 3)" ]; [ -z "$(row 4)" ]
}

@test "direct and transitive dependants are counted; a cycle and a closed dependency do not loop or count" {
  task 1 Open
  task 2 Open "depends_on: [T20261229-000001]"
  task 3 Open "depends_on: [T20261229-000002, T20261229-000001]"
  task 4 Open "depends_on: [T20261229-000005, T20261229-000009]"
  task 5 Open "depends_on: [T20261229-000004]"
  run bash "$ONE"
  [[ "$(row 1)" == *"| 2/2 |"* ]]
  [[ "$(row 2)" == *"| 1/1 |"* ]]
  [[ "$(row 3)" == *"| 0/0 |"* ]]
  [[ "$(row 4)" == *"| 1/1 |"* ]]
  [[ "$(row 5)" == *"| 1/1 |"* ]]
}

@test "a task waiting on the owner stays listed; external waits are shown and grouped" {
  task 1 Open "depends_on: [owner-decision]"
  task 2 Open "depends_on: [T20261229-000003, owner-decision, ext:vendor reply]"
  task 3 Open
  run bash "$ONE"
  [[ "$(row 1)" == *"| owner-decision |"* ]]
  [[ "$(row 2)" == *"| owner-decision, ext:vendor reply |"* ]]
  grep -qx "  owner-decision: T20261229-000001, T20261229-000002" <<<"$output"
  grep -qx "  ext:vendor reply: T20261229-000002" <<<"$output"
}

@test "deadlines are listed soonest first with days left; a past one is flagged" {
  task 1 Open "deadline: 2027-01-10"
  task 2 Open "deadline: 2026-12-27"
  task 3 Open
  run bash "$ONE"
  [[ "$(row 1)" == *"| 2027-01-10 |"* ]]
  grep -qx "  T20261229-000002 2026-12-27 (overdue 2 days) title 2" <<<"$output"
  grep -qx "  T20261229-000001 2027-01-10 (in 12 days) title 1" <<<"$output"
  [ "$(grep -n 'T20261229-000002 2026-12-27' <<<"$output" | cut -d: -f1)" -lt "$(grep -n 'T20261229-000001 2027-01-10' <<<"$output" | cut -d: -f1)" ]
}

@test "epic membership comes from dev/EPICS" {
  mkdir -p dev/EPICS
  printf '### E7 — Demo\n\n- [T20261229-000001](x.md) — member\n- T20261229-000002\n- T20261229-000001 listed twice\n' > dev/EPICS/E7-demo.md
  task 1 Open
  task 2 Open
  task 3 Open
  run bash "$ONE"
  [[ "$(row 1)" == *"| E7 |"* ]]
  [[ "$(row 2)" == *"| E7 |"* ]]
  [[ "$(row 3)" == *"| - | - | - |"* ]]
}

@test "a claim by a peer shows in the claim column" {
  export CCXP_PEER_MODE=1
  task 1 Open "claimed_by: someone-else"
  run bash "$ONE"
  [[ "$(row 1)" == *"| peer:someone-else |"* ]]
}

@test "read first: the most depended-on tasks, then the queue head, at most five, no repeats" {
  task 1 Open
  task 2 Open
  task 3 Open
  task 4 Open
  task 5 Open
  task 6 Open "depends_on: [T20261229-000005]"
  task 7 Open "depends_on: [T20261229-000005, T20261229-000006]"
  run bash "$ONE"
  line="$(grep '^Read first:' <<<"$output")"
  [ "$line" = "Read first: T20261229-000005 T20261229-000006 T20261229-000001 T20261229-000002 T20261229-000003" ]
}

@test "a task missing from queue.md is still listed, after the queued ones" {
  task 1 Open
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20261229-000002: loose\n' > dev/TODO/T20261229-000002-s.md
  run bash "$ONE"
  [[ "$(row 1)" == "1 | "* ]]
  grep -qE '^\+ \| T20261229-000002 ' <<<"$output"
}

@test "--max caps the rows and says how many were left out" {
  task 1 Open; task 2 Open; task 3 Open
  run bash "$ONE" --max 2
  [ -n "$(row 1)" ]; [ -n "$(row 2)" ]; [ -z "$(row 3)" ]
  [[ "$output" == *"(1 more open tasks not shown)"* ]]
}

@test "empty backlog, missing queue and bad flag" {
  run bash "$ONE"
  [ "$status" -eq 0 ]; [[ "$output" == *"No open tasks"* ]]
  TODO_QUEUE_DIR="$BATS_TEST_TMPDIR/none" run bash "$ONE"
  [ "$status" -eq 0 ]; [[ "$output" == *"No dev/TODO"* ]]
  run bash "$ONE" --nope
  [ "$status" -eq 2 ]
}

@test "read-only: the backlog is byte-identical afterwards" {
  task 1 Open "depends_on: [owner-decision]"
  task 2 Open "claimed_by: x"
  before="$(find dev -type f | sort | xargs cksum)"
  run bash "$ONE"
  [ "$status" -eq 0 ]
  [ "$before" = "$(find dev -type f | sort | xargs cksum)" ]
}

@test "router lists one, its verb file runs the script and stays read-only" {
  grep -q '^| `one ' "$REPO_ROOT/task/SKILL.md"
  grep -q 'task/scripts/todo-one.sh' "$REPO_ROOT/task/verbs/one.md"
  grep -q 'ONE thing' "$REPO_ROOT/task/verbs/one.md"
  [ "$(wc -c < "$REPO_ROOT/task/SKILL.md")" -lt 3072 ]
  grep -q 'one' <(grep '^argument-hint' "$REPO_ROOT/task/SKILL.md")
}

@test "a deadline with a trailing comment is read; an unreadable one is flagged, not fatal" {
  task 1 Open "deadline: 2027-01-10   # hard"
  task 2 Open "deadline: soon"
  run bash "$ONE"
  [ "$status" -eq 0 ]
  grep -qx "  T20261229-000001 2027-01-10 (in 12 days) title 1" <<<"$output"
  grep -q "unreadable date" <<<"$output"
}

@test "a duplicate queue line, a queue line without a file and a self-dependency are harmless" {
  task 1 Open "depends_on: [T20261229-000001]"
  echo "- [T20261229-000001](T20261229-000001-s.md): again" >> dev/TODO/queue.md
  echo "- [T20261229-000009](T20261229-000009-s.md): gone" >> dev/TODO/queue.md
  run bash "$ONE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"open: 1"* ]]
  [[ "$(row 1)" == *"| 0/0 |"* ]]
}

@test "the output names the directory the task files are read from" {
  task 1 Open
  run bash "$ONE"
  grep -qx "Task files: $W/dev/TODO" <<<"$output"
}
