#!/usr/bin/env bats
# _queue/queue-check.sh: dev/TODO/queue.md and the open task files agree (T20261230-324379).
# Fixture repos only; never reads this repo's own queue.

load test_helper
QC="$REPO_ROOT/_queue/queue-check.sh"
A=T20000101-000001
B=T20000101-000002
C=T20000101-000003

setup() {
  R="$(make_fixture_repo "$BATS_TEST_TMPDIR/repo")"
  cd "$R"
}

# task <id> [status]
task() { printf -- '---\nstatus: %s\n---\n\n# %s: title\n' "${2:-Open}" "$1" > "dev/TODO/$1-t.md"; }
row() { printf -- '- [%s](%s-t.md): title\n' "$1" "$1" >> dev/TODO/queue.md; }
commit() { git add -A && git commit -qm "${1:-c}"; }

@test "queue-check: rows and open tasks agree" {
  task $A; row $A; task $B "In Progress"; row $B; commit
  run bash "$QC"
  [ "$status" -eq 0 ]
}

@test "queue-check: a row with no file in dev/TODO fails and names the mending command" {
  task $A; row $A; row $B; commit
  run bash "$QC"
  [ "$status" -eq 1 ]
  [[ "$output" == *"stale row: $B"* ]]
  [[ "$output" == *"task/scripts/todo-sweep.sh apply --phase 1"* ]]
  [[ "$output" != *"$A"* ]]
}

@test "queue-check: an open task without a row fails; a Done one does not" {
  task $A; task $B Done; commit
  run bash "$QC"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no row: $A"* ]]
  [[ "$output" != *"$B"* ]]
}

@test "queue-check: the mending command it prints mends what it reports" {
  task $A; row $B; commit
  run bash "$QC"
  [ "$status" -eq 1 ]
  mend="$(sed -n 's/^Mend: //p' <<<"$output")"
  [ -n "$mend" ]
  eval "$mend"
  run bash "$QC"
  [ "$status" -eq 0 ]
}

@test "queue-check: --repo checks another repo and the mending command names it" {
  task $A; commit
  cd "$BATS_TEST_TMPDIR"
  run bash "$QC" --repo "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no row: $A"* ]]
  [[ "$output" == *"--root $R"* ]]
}

@test "queue-check: a repo without queue.md passes" {
  rm dev/TODO/queue.md
  task $A
  run bash "$QC"
  [ "$status" -eq 0 ]
}

@test "queue-check --base: drift already on the base is a warning, not a failure" {
  task $A; row $B; commit base     # base: A has no row, B's row is stale
  git checkout -q -b pr
  task $C; row $C; commit pr
  run bash "$QC" --base main
  [ "$status" -eq 0 ]
  [[ "$output" == *"warning"*"$A"* ]]
  [[ "$output" == *"warning"*"$B"* ]]
}

@test "queue-check --base: drift this branch adds fails, and only that" {
  row $B; commit base
  git checkout -q -b pr
  task $C; commit pr
  run bash "$QC" --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL no row: $C"* ]]
  [[ "$output" != *"FAIL stale row: $B"* ]]
}

@test "queue-check --base: closing a task and leaving its row fails" {
  task $A; row $A; commit base
  git checkout -q -b pr
  git mv "dev/TODO/$A-t.md" "dev/JOURNAL/2000-01-02-$A-t.md"; commit close
  run bash "$QC" --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL stale row: $A"* ]]
}

@test "queue-check --base: a task file with a non-ASCII name is still matched to its row" {
  git config core.quotepath true   # git's default, which quotes such a name
  printf -- '---\nstatus: Open\n---\n' > "dev/TODO/$A-任务.md"; row $A; commit base
  git checkout -q -b pr
  mkdir -p dev/JOURNAL; git mv "dev/TODO/$A-任务.md" dev/JOURNAL/; commit "close, row left"
  run bash "$QC" --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL stale row: $A"* ]]
}

@test "queue-check --base: compares with the merge base, not with the base tip" {
  task $A; row $A; commit base
  git checkout -q -b pr
  task $C; row $C; commit pr
  git checkout -q main
  task $B; commit "main drifts after the branch point"
  git checkout -q pr
  run bash "$QC" --base main
  [ "$status" -eq 0 ]
}

@test "queue-check: usage errors and a base that does not resolve exit 2" {
  commit || true
  run bash "$QC" --bogus; [ "$status" -eq 2 ]
  run bash "$QC" --base; [ "$status" -eq 2 ]
  run bash "$QC" --base no-such-ref
  [ "$status" -eq 2 ]
  [[ "$output" == *"no-such-ref"* ]]
}

@test "repo-checks runs the queue check on PRs against the base branch" {
  wf="$REPO_ROOT/.github/workflows/repo-checks.yml"
  job="$(sed -n '/^  queue-rows:/,/^  [a-z-]*:$/p' "$wf")"
  [[ "$job" == *"_queue/queue-check.sh"* ]]
  [[ "$job" == *"HEAD^1"* ]]
  [[ "$job" == *"fetch-depth: 0"* ]]
}
