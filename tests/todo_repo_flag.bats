#!/usr/bin/env bats
# --repo <name|path> on the read-only /task verbs, /task stage|/task top|/task bottom and
# /task migrate, all through repo-resolve (T20261101-115518). Hermetic: temp
# registry via CLAUDE_CONFIG_DIR, real git repos, nothing outside $BATS_TEST_TMPDIR.

load test_helper

REPOS="$REPO_ROOT/_repos/repos.sh"
TL="$REPO_ROOT/todo/scripts/todo-list.sh"
TN="$REPO_ROOT/todo/scripts/todo-next.sh"
TQ="$REPO_ROOT/todo/scripts/task-query.sh"
QOP="$REPO_ROOT/_queue/queue-op.sh"
A=T20000101-000001
B=T20000101-000002

mkrepo() {
  local d="$1" id="$2"
  mkdir -p "$d/dev/TODO"
  git -C "$d" init -q .
  git_identity "$d"
  printf -- '---\nestimation: 1\nstatus: Open\n---\n\n# %s: Title of %s\n' "$id" "$id" >"$d/dev/TODO/$id-t.md"
  printf '# TODO Queue\n\n- [%s](%s-t.md): Title of %s\n' "$id" "$id" "$id" >"$d/dev/TODO/queue.md"
  git -C "$d" add -A
  git -C "$d" commit -q -m init
}

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/active"
  soft_switch_allow_all
  unset CCXP_REPO TODO_QUEUE_DIR
  mkrepo "$ROOT/here" "$A"
  mkrepo "$ROOT/other-repo" "$B"
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/here"
}

@test "list: default reads the cwd repo, --repo name reads the other" {
  run bash "$TL"; [ "$status" -eq 0 ]; [[ "$output" == *"$A"* ]]; [[ "$output" != *"$B"* ]]
  run bash "$TL" --repo other-repo; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]; [[ "$output" != *"$A"* ]]
  run bash "$TL" --repo=other; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]
}

@test "list: --repo accepts a path and beats the active pointer" {
  bash "$REPOS" switch other-repo >/dev/null
  run bash "$TL" --repo "$ROOT/here"; [ "$status" -eq 0 ]; [[ "$output" == *"$A"* ]]; [[ "$output" != *"$B"* ]]
}

@test "list: --repo composes with other flags (task-query path)" {
  run bash "$TL" --repo other-repo --all --json; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]; [[ "$output" != *"$A"* ]]
}

@test "list: unknown, ambiguous and missing values fail with repo-resolve's codes" {
  run bash "$TL" --repo nosuchrepo; [ "$status" -eq 4 ]
  mkrepo "$ROOT/other-repo2" T20000101-000003
  bash "$REPOS" scan "$ROOT" >/dev/null
  run bash "$TL" --repo other; [ "$status" -eq 3 ]; [[ "$output" == *"ambiguous"* ]]
  run bash "$TL" --repo; [ "$status" -eq 2 ]
}

@test "next: --repo reads another repo, even with --skip-gated" {
  run bash "$TN" --repo other-repo; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]; [[ "$output" != *"$A"* ]]
  run bash "$TN" --skip-gated --repo other-repo; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]
  run bash "$TN" --skip-gated; [ "$status" -eq 0 ]; [[ "$output" == *"$A"* ]]
}

@test "task-query.sh: --repo name" {
  run bash "$TQ" --repo other-repo --json; [ "$status" -eq 0 ]; [[ "$output" == *"$B"* ]]
}

@test "queue-op: --repo takes a registry name; a real directory still works" {
  run bash "$QOP" top --dry-run --repo other-repo "$B"; [ "$status" -eq 0 ]; [[ "$output" == *"CHANGED="* ]]
  run bash "$QOP" top --dry-run --repo "$ROOT/other-repo" "$B"; [ "$status" -eq 0 ]
  run bash "$QOP" top --dry-run --repo nosuchrepo "$B"; [ "$status" -eq 2 ]
  # the default stays the cwd repo: B is not a task of "here"
  run bash "$QOP" top --dry-run "$B"; [ "$status" -eq 1 ]
}

@test "migrate-task: target may be a registry name" {
  source "$REPO_ROOT/migrate-task/scripts/migrate.sh"
  run migrate-task "$A" other-repo --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"$ROOT/other-repo/dev/TODO/$A-t.md"* ]]
  run migrate-task "$A" nosuchrepo --dry-run
  [ "$status" -eq 4 ]
}
