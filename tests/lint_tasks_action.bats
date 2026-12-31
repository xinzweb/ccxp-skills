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

# _run_step <base ref> [clone option...]
_run_step() {
  local base="$1"; shift
  git clone -q "$@" --branch merge "file://$ORIGIN" "$BATS_TEST_TMPDIR/work"
  run env GITHUB_WORKSPACE="$BATS_TEST_TMPDIR/work" GITHUB_ACTION_PATH="$ACTION" GITHUB_BASE_REF="$base" \
    bash "$BATS_TEST_TMPDIR/step.sh"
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
