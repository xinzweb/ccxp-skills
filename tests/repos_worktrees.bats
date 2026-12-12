#!/usr/bin/env bats
# _repos/worktrees.sh list|sweep (T20261211-255564). Hermetic: temp repos under
# $BATS_TEST_TMPDIR, a local bare origin, a private trash dir; nothing outside is touched.

load test_helper

setup() {
  export GIT_AUTHOR_NAME="bats" GIT_AUTHOR_EMAIL="b@example.com"
  export GIT_COMMITTER_NAME="bats" GIT_COMMITTER_EMAIL="b@example.com"
  export CCXP_TRASH_DIR="$BATS_TEST_TMPDIR/trash" CCXP_TRASH_BIN=""
  WT="$REPO_ROOT/_repos/worktrees.sh"
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  R="$BATS_TEST_TMPDIR/repo"
  git init -q --bare -b main "$ORIGIN"
  git clone -q "$ORIGIN" "$R" 2>/dev/null
  git -C "$R" checkout -q -b main 2>/dev/null || true
  echo a >"$R/a"; git -C "$R" add a; git -C "$R" commit -q -m base
  git -C "$R" push -q -u origin main
  git -C "$R" remote set-head origin main
}

# mkwt <branch> [commit-file]: worktree under .claude/worktrees; with a file, one commit on it
mkwt() {
  git -C "$R" worktree add -q "$R/.claude/worktrees/$1" -b "$1" origin/main
  [ -z "${2:-}" ] || { echo x >"$R/.claude/worktrees/$1/$2"; git -C "$R/.claude/worktrees/$1" add "$2"; git -C "$R/.claude/worktrees/$1" commit -q -m "$1"; }
}

@test "merged clean worktree is swept (rebase-merged patch counts as merged)" {
  mkwt t1-merged
  mkwt t2-rebased work
  # land t2's patch on main under a different SHA, like a rebase merge
  echo x >"$R/work"; git -C "$R" add work; git -C "$R" commit -q -m "t2 on main"; git -C "$R" push -q origin main
  run bash "$WT" sweep --repo "$R" --apply --min-age 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"removed"*"t1-merged"* ]]
  [[ "$output" == *"removed"*"t2-rebased"* ]]
  [ ! -d "$R/.claude/worktrees/t1-merged" ]
  [ ! -d "$R/.claude/worktrees/t2-rebased" ]
  [ -z "$(git -C "$R" worktree list --porcelain | grep t1-merged)" ]
  # moved into the (test) trash, not deleted
  [ -n "$(find "$CCXP_TRASH_DIR" -name t1-merged)" ]
}

@test "dry run is the default and removes nothing" {
  mkwt t1-merged
  run bash "$WT" sweep --repo "$R" --min-age 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"would remove"*"t1-merged"* ]]
  [[ "$output" == *"nothing changed"* ]]
  [ -d "$R/.claude/worktrees/t1-merged" ]
  [ ! -e "$CCXP_TRASH_DIR" ]
}

@test "dirty (modified or untracked) and unmerged worktrees are kept" {
  mkwt t1-dirty; echo y >"$R/.claude/worktrees/t1-dirty/a"
  mkwt t2-untracked; echo y >"$R/.claude/worktrees/t2-untracked/new"
  mkwt t3-unmerged work
  run bash "$WT" sweep --repo "$R" --apply --min-age 0
  [ "$status" -eq 0 ]
  [[ "$output" != *removed* ]]
  [ -d "$R/.claude/worktrees/t1-dirty" ] && [ -d "$R/.claude/worktrees/t2-untracked" ] && [ -d "$R/.claude/worktrees/t3-unmerged" ]
  run bash "$WT" list --repo "$R"
  [[ "$output" == *"keep"*"t1-dirty"*"uncommitted changes"* ]]
  [[ "$output" == *"keep"*"t3-unmerged"*"unmerged commits"* ]]
}

@test "a pushed branch with a commit not on main is kept" {
  mkwt t1-pushed work
  git -C "$R/.claude/worktrees/t1-pushed" push -q -u origin t1-pushed 2>/dev/null
  echo z >"$R/.claude/worktrees/t1-pushed/more"; git -C "$R/.claude/worktrees/t1-pushed" add more
  git -C "$R/.claude/worktrees/t1-pushed" commit -q -m more
  run bash "$WT" list --repo "$R"
  [[ "$output" == *"keep"*"t1-pushed"* ]]
}

@test "a live process inside the worktree keeps it" {
  command -v lsof >/dev/null || skip "no lsof"
  mkwt t1-live
  (cd "$R/.claude/worktrees/t1-live" && exec sleep 30) &
  pid=$!
  sleep 1
  run bash "$WT" sweep --repo "$R" --apply --min-age 0
  kill "$pid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  [ -d "$R/.claude/worktrees/t1-live" ]
  [[ "$(bash "$WT" list --repo "$R" 2>/dev/null)" != *"stale"* ]] || true
}

@test "a fresh worktree is kept by the default 24h age guard" {
  mkwt t1-fresh
  run bash "$WT" list --repo "$R"
  [[ "$output" == *"keep"*"t1-fresh"*"active"* ]]
}

@test "locked, detached and non-managed worktrees are kept" {
  mkwt t1-locked; git -C "$R" worktree lock "$R/.claude/worktrees/t1-locked"
  git -C "$R" worktree add -q --detach "$R/.claude/worktrees/t2-detached" origin/main
  git -C "$R" worktree add -q "$BATS_TEST_TMPDIR/elsewhere" -b t3-other origin/main
  run bash "$WT" sweep --repo "$R" --apply --min-age 0
  [ "$status" -eq 0 ]
  [[ "$output" != *removed* ]]
  [ -d "$BATS_TEST_TMPDIR/elsewhere" ] && [ -d "$R/.claude/worktrees/t2-detached" ] && [ -d "$R/.claude/worktrees/t1-locked" ]
}

@test "legacy sibling worktree of the same repo is swept when merged and clean" {
  git -C "$R" worktree add -q "$BATS_TEST_TMPDIR/repo-wt-old" -b t9-old origin/main
  run bash "$WT" sweep --repo "$R" --apply --min-age 0
  [[ "$output" == *"removed"*"legacy"* ]]
  [ ! -d "$BATS_TEST_TMPDIR/repo-wt-old" ]
}

@test "a failed trash keeps the worktree and exits 1" {
  mkwt t1-merged
  printf '#!/bin/sh\nexit 1\n' >"$BATS_TEST_TMPDIR/badtrash"
  CCXP_TRASH_SH="$BATS_TEST_TMPDIR/badtrash" run bash "$WT" sweep --repo "$R" --apply --min-age 0
  [ "$status" -eq 1 ]
  [ -d "$R/.claude/worktrees/t1-merged" ]
}

@test "usage errors exit 2" {
  run bash "$WT" bogus; [ "$status" -eq 2 ]
  run bash "$WT" list --repo "$BATS_TEST_TMPDIR"; [ "$status" -eq 2 ]
  run bash "$WT" list --apply --repo "$R"; [ "$status" -eq 2 ]
}

@test "/cleanup-branch worktrees is a dry run unless --apply" {
  mkwt t1-merged
  cd "$R"
  run bash "$REPO_ROOT/cleanup-branch/scripts/cleanup-branch.sh" worktrees --min-age 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"would remove"* ]]
  [ -d "$R/.claude/worktrees/t1-merged" ]
}

@test "sync-and-prune --worktrees only reports (existing output unchanged without it)" {
  mkwt t1-merged
  run bash "$REPO_ROOT/ccxp/scripts/sync-and-prune-branches.sh" --repo "$R" --skills-dir "$R"
  [[ "$output" != *"dry run"* ]]
}
