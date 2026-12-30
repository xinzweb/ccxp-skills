#!/usr/bin/env bats
# Tests for _taskid/in-this-repo.sh — clone-locality guard (T20260626-298293),
# reworked under T20260928-324939 so the cross-repo case points at a clonable
# slug instead of inviting reuse of the sibling's existing local clone (the
# "own clone, always" policy — build-pipeline-repo
# dev/JOURNAL/2026-05-13-T20260513-403409-focus-phase-1.5-ephemeral-clone.md).

load test_helper
setup() {
  source "$REPO_ROOT/_taskid/in-this-repo.sh"
  # Keep a developer's real repo registry out of these tests.
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/claude-config"

  # Hermetic sandbox: cwd repo + one sibling repo, as peer dirs.
  cd "$BATS_TEST_TMPDIR"
  mkdir -p cwd-repo sibling-repo
  cd cwd-repo
  git init -q .
  git remote add origin https://github.com/your-org/build-pipeline-repo.git
  mkdir -p dev/TODO dev/PARKING dev/JOURNAL

  cd "$BATS_TEST_TMPDIR/sibling-repo"
  git init -q .
  git remote add origin https://github.com/your-org/hub-repo.git
  mkdir -p dev/TODO
  touch dev/TODO/T20260928-999999-cross-repo-task.md

  cd "$BATS_TEST_TMPDIR/cwd-repo"
}

@test "present in dev/TODO -> exit 0, no banner" {
  touch dev/TODO/T20260101-000001-here.md
  run taskid-in-this-repo T20260101-000001
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "closed (JOURNAL only) -> exit 3, distinct message" {
  touch dev/JOURNAL/2026-01-01-T20260101-000002-closed.md
  run taskid-in-this-repo T20260101-000002
  [ "$status" -eq 3 ]
  [[ "$output" == *"already closed"* ]]
}

@test "cross-repo warn-only -> exit 2, banner names a clonable slug, not a cd instruction" {
  run taskid-in-this-repo T20260928-999999
  [ "$status" -eq 2 ]
  [[ "$output" != *"Switch to that clone before working it"* ]]
  [[ "$output" == *"clone it fresh"* ]]
  [[ "$output" == *"your-org/hub-repo"* ]]
  # The local path may still be surfaced as diagnostic info, but the
  # instruction on it must read "do not cd into it", never an invitation.
  [[ "$output" == *"a local clone also exists at:"*"do not cd into it"* ]]
}

@test "cross-repo warn-only, no local sibling found -> banner still actionable, no bare 'Clone:' line" {
  run taskid-in-this-repo T20260101-000099-truly-unknown
  [ "$status" -eq 2 ]
  [[ "$output" == *"clone it fresh"* ]]
  [[ "$output" == *"could not be auto-detected"* ]]
  [[ "$output" != *"Clone: "* ]]
}

@test "cross-repo strict mode -> exit 1, refuses" {
  DRIVE_STRICT_CLONE=1 run taskid-in-this-repo T20260928-999999
  [ "$status" -eq 1 ]
  [[ "$output" == *"Refusing"* ]]
}

@test "in-this-repo--sibling-slug resolves owner/repo from the sibling's origin" {
  run in-this-repo--sibling-slug T20260928-999999
  [ "$status" -eq 0 ]
  [ "$output" = "your-org/hub-repo" ]
}

@test "in-this-repo--sibling-slug prints nothing when no sibling matches" {
  run in-this-repo--sibling-slug T20260101-999999-nonexistent
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "in-this-repo--sibling-slug prints nothing when MORE THAN ONE sibling matches (true ambiguity)" {
  mkdir -p "$BATS_TEST_TMPDIR/sibling-repo-2/dev/TODO"
  cd "$BATS_TEST_TMPDIR/sibling-repo-2"
  git init -q .
  git remote add origin https://github.com/your-org/another-hub-repo.git
  touch dev/TODO/T20260928-999999-cross-repo-task.md
  cd "$BATS_TEST_TMPDIR/cwd-repo"

  run in-this-repo--sibling-slug T20260928-999999
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "in-this-repo--sibling-path finds a repo under a second root via the registry" {
  other="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/second-root/hub-two"
  mkdir -p "$other/dev/TODO"
  git -C "$other" init -q .
  touch "$other/dev/TODO/T20261031-777777-elsewhere.md"
  cd "$BATS_TEST_TMPDIR/cwd-repo"
  run bash "$REPO_ROOT/_repos/repos.sh" scan "$BATS_TEST_TMPDIR/second-root"
  [ "$status" -eq 0 ]
  run in-this-repo--sibling-path T20261031-777777
  [ "$status" -eq 0 ]
  [ "$output" = "$other" ]
}

@test "in-this-repo--sibling-path falls back to the peer-dir glob when repos.sh is broken" {
  printf '#!/bin/sh\nexit 127\n' >"$BATS_TEST_TMPDIR/broken-repos.sh"
  chmod +x "$BATS_TEST_TMPDIR/broken-repos.sh"
  CCXP_REPOS_SH="$BATS_TEST_TMPDIR/broken-repos.sh" run in-this-repo--sibling-path T20260928-999999
  [ "$status" -eq 0 ]
  [ "$output" = "$(cd "$BATS_TEST_TMPDIR/sibling-repo" && pwd -P)" ]
}

@test "in-this-repo--sibling-path does not report its own main repo from a linked worktree" {
  cd "$BATS_TEST_TMPDIR/cwd-repo"
  git config user.email t@example.com; git config user.name t; git config commit.gpgsign false
  git commit -q --allow-empty -m init
  touch dev/TODO/T20261031-555555-mine.md
  git worktree add -q "$BATS_TEST_TMPDIR/cwd-wt" -b wt-branch
  mkdir -p "$BATS_TEST_TMPDIR/cwd-wt/dev/TODO"
  cd "$BATS_TEST_TMPDIR/cwd-wt"
  run in-this-repo--sibling-path T20261031-555555
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "--repo <path> checks that clone, not the cwd repo (T20261214-565295)" {
  touch "$BATS_TEST_TMPDIR/sibling-repo/dev/TODO/T20260101-000050-there.md"
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" T20260101-000050
  [ "$status" -ne 0 ]
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" --repo "$BATS_TEST_TMPDIR/sibling-repo" T20260101-000050
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" T20260101-000050 --repo="$BATS_TEST_TMPDIR/sibling-repo"
  [ "$status" -eq 0 ]
}

@test "--repo reports a task closed in that clone as closed (3), naming its slug" {
  mkdir -p "$BATS_TEST_TMPDIR/sibling-repo/dev/JOURNAL"
  touch "$BATS_TEST_TMPDIR/sibling-repo/dev/JOURNAL/2026-01-01-T20260101-000051-done.md"
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" --repo "$BATS_TEST_TMPDIR/sibling-repo" T20260101-000051
  [ "$status" -eq 3 ]
  [[ "$output" == *"your-org/hub-repo"* ]]
}

@test "--repo with a missing folder or no value is a usage error (2), never a silent fallback" {
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" --repo "$BATS_TEST_TMPDIR/nope" T20260101-000050
  [ "$status" -eq 2 ]
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" T20260101-000050 --repo
  [ "$status" -eq 2 ]
}

@test "--repo active follows the session's record; no record falls back to the cwd repo" {
  touch "$BATS_TEST_TMPDIR/sibling-repo/dev/TODO/T20260101-000052-there.md"
  touch dev/TODO/T20260101-000053-here.md
  # no record: active-resolve is the cwd repo
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" --repo active T20260101-000053
  [ "$status" -eq 0 ]
  run bash "$REPO_ROOT/_taskid/in-this-repo.sh" --repo active T20260101-000052
  [ "$status" -ne 0 ]
}

@test "in-this-repo--sibling-slug reads an SSH host alias origin (T20261230-324379)" {
  printf '#!/bin/sh\ncase "$2" in github-work) echo "hostname github.com" ;; *) echo "hostname $2" ;; esac\n' > "$BATS_TEST_TMPDIR/ssh-stub"
  chmod +x "$BATS_TEST_TMPDIR/ssh-stub"
  export CCXP_SSH="$BATS_TEST_TMPDIR/ssh-stub"
  git -C "$BATS_TEST_TMPDIR/sibling-repo" remote set-url origin git@github-work:your-org/hub-repo.git
  run in-this-repo--sibling-slug T20260928-999999
  [ "$status" -eq 0 ]
  [ "$output" = "your-org/hub-repo" ]
}
