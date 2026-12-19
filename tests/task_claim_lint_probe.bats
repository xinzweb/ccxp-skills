#!/usr/bin/env bats
# T20261216-857937: the claim writes a runtime key only when the target repo's task lint allows it.
# Fixtures only: throwaway repos, a local git repo standing in for the lint host (no network).

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  isolate_claimant_state
  export TASK_CLAIM_QUIET=1
  export CLAUDE_CODE_SESSION_ID=cafe0000-1111-2222-3333-444455556666
  source "$REPO_ROOT/_session/task_claim.sh"
  LINT="$REPO_ROOT/repo-conventions/scripts/lint_tasks.py"
  R="$BATS_TEST_TMPDIR/repo"; mkdir -p "$R/dev/TODO"; git init -q -b main "$R"; git_identity "$R"
  cat > "$R/dev/TODO/T20261216-000001-fixture.md" <<'TASK'
---
status: Open
estimation: 1
claimed_by:
---

# T20261216-000001: fixture
TASK
  F="$R/dev/TODO/T20261216-000001-fixture.md"
  export TASK_CLAIM_DIR="$R/dev/TODO"
}

# the 7.15.0 lint (no claimed_session), vendored as a fixture: CI checkouts carry no tags
_old_lint() { cat "$REPO_ROOT/tests/fixtures/lint_tasks_v7.15.0.py"; }

@test "no lint found: every runtime key is written, as before" {
  _tc_acquire T20261216-000001 >/dev/null
  [ -n "$(_tc_fm_get "$F" claimed_session)" ]
  [ -n "$(_tc_fm_get "$F" claimed_role)" ]
}

@test "a vendored lint without claimed_session: the key is skipped and the claim lints clean" {
  mkdir -p "$R/repo-conventions/scripts"; _old_lint > "$R/repo-conventions/scripts/lint_tasks.py"
  run python3 -I "$R/repo-conventions/scripts/lint_tasks.py" --changed "$F"
  [ "$status" -eq 0 ]
  TASK_CLAIM_QUIET= run --separate-stderr _tc_acquire T20261216-000001
  [[ "$output" == *acquired* ]]
  [[ "$stderr" == *"skipping claimed_session"* ]]
  [ -z "$(_tc_fm_get "$F" claimed_session)" ]
  grep -q '^claimed_by: cc1-' "$F"
  ! grep -q '^claimed_session' "$F"
  run python3 -I "$R/repo-conventions/scripts/lint_tasks.py" --changed "$F"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the same vendored old lint: a repeat acquire keeps the key absent" {
  mkdir -p "$R/repo-conventions/scripts"; _old_lint > "$R/repo-conventions/scripts/lint_tasks.py"
  _tc_acquire T20261216-000001 >/dev/null 2>&1
  _tc_acquire T20261216-000001 >/dev/null 2>&1
  ! grep -q '^claimed_session' "$F"
  _tc_release T20261216-000001 Open >/dev/null 2>&1
  ! grep -q '^claimed_session' "$F"
}

@test "a vendored current lint: the key is written" {
  mkdir -p "$R/repo-conventions/scripts"; cp "$LINT" "$R/repo-conventions/scripts/lint_tasks.py"
  _tc_acquire T20261216-000001 >/dev/null 2>&1
  [ "$(_tc_fm_get "$F" claimed_session)" = 55556666 ]
}

@test "a vendored lint that cannot be parsed: the key is skipped" {
  mkdir -p "$R/repo-conventions/scripts"; printf 'def (:\n' > "$R/repo-conventions/scripts/lint_tasks.py"
  run --separate-stderr lint_probe_allows "$F" claimed_session
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"could not be loaded"* ]]
}

@test "workflow-ref case: the lint is read at the named ref from a local git fixture" {
  H="$BATS_TEST_TMPDIR/host"; mkdir -p "$H/repo-conventions/scripts"; git init -q -b main "$H"; git_identity "$H"
  _old_lint > "$H/repo-conventions/scripts/lint_tasks.py"
  git -C "$H" add -A; git -C "$H" commit -q -m old; git -C "$H" tag v-old
  cp "$LINT" "$H/repo-conventions/scripts/lint_tasks.py"
  git -C "$H" commit -q -am new; git -C "$H" tag v-new
  export LINT_PROBE_GIT_DIR="$H"
  mkdir -p "$R/.github/workflows"
  printf 'jobs:\n  l:\n    steps:\n      - uses: acme/ccxp-skills/actions/lint-tasks@v-old\n' > "$R/.github/workflows/lint.yml"
  run --separate-stderr lint_probe_allows "$F" claimed_session
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"acme/ccxp-skills@v-old"* ]]
  run lint_probe_allows "$F" claimed_by
  [ "$status" -eq 0 ]
  printf 'jobs:\n  l:\n    steps:\n      - uses: acme/ccxp-skills/actions/lint-tasks@v-new\n' > "$R/.github/workflows/lint.yml"
  run lint_probe_allows "$F" claimed_session
  [ "$status" -eq 0 ]
}

@test "workflow-ref case: a ref that cannot be read skips the key" {
  export LINT_PROBE_GIT_DIR="$BATS_TEST_TMPDIR/nowhere"
  mkdir -p "$R/.github/workflows"
  printf '      - uses: acme/ccxp-skills/actions/lint-tasks@nope\n' > "$R/.github/workflows/lint.yml"
  run --separate-stderr lint_probe_allows "$F" claimed_role
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"could not be read"* ]]
}

@test "a workflow that names no lint-tasks action: key written" {
  mkdir -p "$R/.github/workflows"; printf 'name: x\n' > "$R/.github/workflows/ci.yml"
  run lint_probe_allows "$F" claimed_session
  [ "$status" -eq 0 ]
}

@test "forced takeover on a rejecting lint skips claimed_takeover_from and claimed_role" {
  mkdir -p "$R/repo-conventions/scripts"
  _old_lint | sed 's/"claimed_role", //' > "$R/repo-conventions/scripts/lint_tasks.py"
  sed -i.bak 's/^claimed_by:$/claimed_by: someone-else/' "$F"; rm -f "$F.bak"
  _tc_acquire T20261216-000001 --force >/dev/null 2>&1
  ! grep -q '^claimed_takeover_from' "$F"
  ! grep -q '^claimed_role' "$F"
  grep -q '^claimed_by: cc1-' "$F"
}
