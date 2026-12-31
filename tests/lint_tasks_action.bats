#!/usr/bin/env bats
# The changed-files step of actions/lint-tasks (T20261231-425455): a diff that fails must not
# leave the schema lint passing over no file.

load test_helper

ACTION="$REPO_ROOT/actions/lint-tasks"

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  ORIGIN="$BATS_TEST_TMPDIR/origin"
  git init -q -b main "$ORIGIN"
  mkdir -p "$ORIGIN/dev/TODO"
  echo base > "$ORIGIN/README.md"
  git -C "$ORIGIN" add -A
  git -C "$ORIGIN" commit -q -m base
  # the step's script, as the runner gets it
  python3 -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["runs"]["steps"][-1]["run"])' \
    "$ACTION/action.yml" | sed 's/\${{ inputs.mode }}/changed/' > "$BATS_TEST_TMPDIR/step.sh"
}

# _pr <file under dev/TODO> <status>: a pull request's merge commit, on branch `merge`
_pr() {
  git -C "$ORIGIN" switch -q -c pr main
  printf -- '---\nstatus: %s\nestimation: 1\nsource: t\ntype: bug\ndescription: "d"\n---\n\n# T20000101-000001: t\n' "$2" > "$ORIGIN/dev/TODO/$1"
  git -C "$ORIGIN" add -A
  git -C "$ORIGIN" commit -q -m task
  git -C "$ORIGIN" switch -q -c merge main
  git -C "$ORIGIN" merge -q --no-ff -m merge pr
}

# _run_step <base ref> [clone option...]: as for a push; with AS_PR=1 as for a pull request, whose
# GITHUB_SHA is the merge commit that is checked out
_run_step() {
  local base="$1" ref=refs/heads/merge; shift
  [ -z "${AS_PR:-}" ] || ref=refs/pull/1/merge
  git clone -q "$@" --branch "${CHECKOUT:-merge}" "file://$ORIGIN" "$BATS_TEST_TMPDIR/work"
  COMMITS_BEFORE="$(git -C "$BATS_TEST_TMPDIR/work" rev-list --count HEAD)"
  run env GITHUB_WORKSPACE="$BATS_TEST_TMPDIR/work" GITHUB_ACTION_PATH="$ACTION" GITHUB_BASE_REF="$base" \
    GITHUB_REF="$ref" GITHUB_SHA="$(git -C "$BATS_TEST_TMPDIR/work" rev-parse HEAD)" \
    bash "$BATS_TEST_TMPDIR/step.sh"
}

# the base gets a bad task file before the pull request, and mends it after the merge commit was made
_base_mends_later() {
  local f="$ORIGIN/dev/TODO/T20000101-000009-old.md"
  printf -- '---\nstatus: Nonsense\n---\n\n# T20000101-000009: t\n' > "$f"
  git -C "$ORIGIN" add -A
  git -C "$ORIGIN" commit -q -m old
  git -C "$ORIGIN" switch -q -c pr main
  echo x > "$ORIGIN/other.txt"
  git -C "$ORIGIN" add -A
  git -C "$ORIGIN" commit -q -m other
  git -C "$ORIGIN" switch -q -c merge main
  git -C "$ORIGIN" merge -q --no-ff -m merge pr
  git -C "$ORIGIN" switch -q main
  printf -- '---\nstatus: Open\n---\n\n# T20000101-000009: t\n' > "$f"
  git -C "$ORIGIN" commit -q -am mended
}

@test "a pull request is not failed for a file only its base changed, and a full checkout stays full" {
  _base_mends_later
  AS_PR=1 _run_step main
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git -C "$BATS_TEST_TMPDIR/work" rev-parse --is-shallow-repository)" = false ]
}

@test "a shallow pull request checkout lints its own changes only, though the base moved on" {
  _base_mends_later
  AS_PR=1 _run_step main --depth=1
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" != *"000009-old.md"* ]]
}

@test "a shallow pull request checkout still lints the changed task file" {
  _pr T20000101-000001-bad.md Nonsense
  AS_PR=1 _run_step main --depth=1
  [ "$status" -ne 0 ] || { echo "$output"; false; }
  [[ "$output" == *"T20000101-000001-bad.md"* ]]
}

@test "a shallow checkout of the pull request's head is not failed for a file only its base changed" {
  _base_mends_later
  CHECKOUT=pr _run_step main --depth=1
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" != *"000009-old.md"* ]]
}

@test "a shallow checkout of the pull request's head lints the task file it changed" {
  _pr T20000101-000001-bad.md Nonsense
  CHECKOUT=pr _run_step main --depth=1
  [ "$status" -ne 0 ] || { echo "$output"; false; }
  [[ "$output" == *"T20000101-000001-bad.md"* ]]
}

@test "history the checkout already has is not cut" {
  local i
  for i in 1 2 3 4 5 6; do git -C "$ORIGIN" commit -q --allow-empty -m "c$i"; done
  _pr T20000101-000001-good.md Open
  AS_PR=1 _run_step main --depth=5
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git -C "$BATS_TEST_TMPDIR/work" rev-list --count HEAD)" -ge "$COMMITS_BEFORE" ]
}

@test "a full checkout that is no merge commit of GitHub's stays full when the base moved on" {
  _base_mends_later
  _run_step main
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git -C "$BATS_TEST_TMPDIR/work" rev-parse --is-shallow-repository)" = false ]
}

@test "a full checkout lints the changed task file" {
  _pr T20000101-000001-bad.md Nonsense
  _run_step main
  [ "$status" -ne 0 ]
  [[ "$output" == *"T20000101-000001-bad.md"* ]]
}

@test "a shallow checkout, with no merge base, still lints the changed task file" {
  _pr T20000101-000001-bad.md Nonsense
  _run_step main --depth=1
  [ "$status" -ne 0 ] || { echo "$output"; false; }
  [[ "$output" == *"T20000101-000001-bad.md"* ]]
}

@test "a shallow checkout with a good task file passes" {
  _pr T20000101-000001-good.md Open
  _run_step main --depth=1
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"T20000101-000001-good.md"* ]]
}

@test "a changed task file with a letter outside ASCII in its name is linted" {
  _pr T20000101-000001-café.md Nonsense
  _run_step main
  [ "$status" -ne 0 ] || { echo "$output"; false; }
}

@test "no base branch to compare with: it says that no file's schema was checked" {
  _pr T20000101-000001-bad.md Nonsense
  _run_step no-such-branch --depth=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"*"schema of no file was checked"* ]]
}
