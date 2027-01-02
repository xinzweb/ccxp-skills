#!/usr/bin/env bats
# Tests for _worktree/self-isolate.sh (T20261020-260751): a bare origin and a plain clone.

load test_helper
SI="$REPO_ROOT/_worktree/self-isolate.sh"

setup() {
  unset WS_NO_ISOLATE DRIVE_NO_ISOLATE
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  CLONE="$BATS_TEST_TMPDIR/clone"
  git init -q --bare -b main "$ORIGIN"
  git clone -q "$ORIGIN" "$CLONE" 2>/dev/null; git_identity "$CLONE"
  git -C "$CLONE" checkout -q -b main 2>/dev/null || true
  echo a > "$CLONE/a.txt"; git -C "$CLONE" add -A; git -C "$CLONE" commit -qm init
  git -C "$CLONE" push -q origin main
  mkdir -p "$CLONE/sub/dir"
}

@test "acquire creates worktree" {
  cd "$CLONE"
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "$(cd "$CLONE" && pwd -P)/.claude/worktrees/t1-demo" ] || [ "${lines[-1]}" = "$CLONE/.claude/worktrees/t1-demo" ]
  [ -f "$CLONE/.claude/worktrees/t1-demo/a.txt" ]
  [ "$(git -C "$CLONE/.claude/worktrees/t1-demo" rev-parse --abbrev-ref HEAD)" = "t1-demo" ]
}

@test "acquire accepts T-prefixed and bare ids as the same worktree" {
  cd "$CLONE"
  p1="$(bash "$SI" acquire T20261020-260751 x 2>/dev/null)"
  p2="$(bash "$SI" acquire 20261020-260751 x 2>/dev/null)"
  [ "$p1" = "$p2" ]; [[ "$p1" == */t20261020-260751-x ]]
}

@test "acquire is idempotent" {
  cd "$CLONE"
  p1="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 0 ]
  [ "$output" = "$p1" ]
  [ "$(git worktree list | wc -l)" -eq 2 ]
}

@test "acquire from inside a worktree returns the same main-rooted path" {
  cd "$CLONE"
  p1="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  cd "$p1"
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 0 ]; [ "$output" = "$p1" ]
}

@test "acquire bases the worktree on a fresh origin/main" {
  cd "$CLONE"
  other="$BATS_TEST_TMPDIR/other"; git clone -q "$ORIGIN" "$other"; git_identity "$other"
  echo b > "$other/b.txt"; git -C "$other" add -A; git -C "$other" commit -qm b; git -C "$other" push -q origin main
  p="$(bash "$SI" acquire T2 fresh 2>/dev/null)"
  [ -f "$p/b.txt" ]
}

@test "acquire rejects bad arguments and a missing origin without touching the clone" {
  cd "$CLONE"
  run bash "$SI" acquire T1; [ "$status" -eq 2 ]
  run bash "$SI" acquire T1 "bad/slug"; [ "$status" -eq 2 ]
  git -C "$CLONE" remote remove origin
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 3 ]; [[ "$output" == *"--no-isolate"* ]]
  [ ! -e "$CLONE/.claude/worktrees" ]
}

@test "acquire after release resumes on the surviving branch" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  echo work > "$p/w.txt"; git -C "$p" add -A; git -C "$p" commit -qm w
  bash "$SI" release "$p"
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 0 ]
  [ -f "$p/w.txt" ]
}

@test "acquire fails loudly when the branch is checked out in another worktree" {
  cd "$CLONE"; git worktree add -q "$BATS_TEST_TMPDIR/elsewhere" -b t1-demo
  run bash "$SI" acquire T1 demo
  [ "$status" -eq 1 ]
}

@test "acquire keeps .claude/worktrees out of git status" {
  cd "$CLONE"
  bash "$SI" acquire T1 demo >/dev/null 2>&1
  [ -z "$(git -C "$CLONE" status --porcelain)" ]
}

@test "release resolves a symlinked path" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  ln -s "$(dirname "$p")" "$BATS_TEST_TMPDIR/wtlink"
  run bash "$SI" release "$BATS_TEST_TMPDIR/wtlink/$(basename "$p")"
  [ "$status" -eq 0 ]; [ ! -d "$p" ]
}

@test "the helper parses under the stock macOS bash 3.2 syntax rules" {
  ! grep -nE '\$\{[a-z_]+(,,|\^\^)' "$SI"
}

@test "release removes worktree" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ ! -d "$p" ]
  [ "$(git worktree list | wc -l)" -eq 1 ]
}

@test "release refuses a main clone, ignored files and all, and moves nothing (T20261231-959746)" {
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nexit 1\n' "$BATS_TEST_TMPDIR/trash.log" > "$BATS_TEST_TMPDIR/trash-stub.sh"
  echo secret.txt >> "$CLONE/.git/info/exclude"
  echo x > "$CLONE/secret.txt"
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  for from in "$CLONE" "$p"; do
    cd "$from"
    run env CCXP_TRASH_SH="$BATS_TEST_TMPDIR/trash-stub.sh" bash "$SI" release "$CLONE"
    [ "$status" -eq 1 ]
    [[ "$output" == *"main working tree"* ]]
    [ ! -e "$BATS_TEST_TMPDIR/trash.log" ]
    [ -f "$CLONE/a.txt" ] && [ -d "$p" ]
  done
  # a git hook in a linked worktree exports GIT_DIR, which would answer for the worktree
  run env GIT_DIR="$CLONE/.git/worktrees/t1-demo" CCXP_TRASH_SH="$BATS_TEST_TMPDIR/trash-stub.sh" bash "$SI" release "$CLONE"
  [ "$status" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/trash.log" ]
}

@test "release keeps a worktree git cannot read, and does not call it a main one (T20261231-959746)" {
  cd "$CLONE"
  p="$BATS_TEST_TMPDIR/outside"
  git worktree add -q "$p" -b broken
  echo "gitdir: $BATS_TEST_TMPDIR/nowhere" > "$p/.git"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [[ "$output" == *"cannot read"* ]] && [[ "$output" != *"main working tree"* ]]
  [ -d "$p" ]
}

@test "release is idempotent" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  bash "$SI" release "$p"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  run bash "$SI" release "$BATS_TEST_TMPDIR/never-existed"
  [ "$status" -eq 0 ]
}

@test "already-isolated detection skips inside a linked worktree" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  cd "$p"
  run bash "$SI" isolated; [ "$status" -eq 0 ]
  mkdir -p "$p/sub"; cd "$p/sub"
  run bash "$SI" isolated; [ "$status" -eq 0 ]
}

@test "already-isolated detection does not skip in a plain clone, even from a subdirectory" {
  cd "$CLONE"
  run bash "$SI" isolated; [ "$status" -eq 1 ]
  cd "$CLONE/sub/dir"
  run bash "$SI" isolated; [ "$status" -eq 1 ]
}

@test "already-isolated detection does not skip a plain clone reached through a symlink" {
  ln -s "$CLONE" "$BATS_TEST_TMPDIR/link"
  cd "$BATS_TEST_TMPDIR/link/sub"
  run bash "$SI" isolated; [ "$status" -eq 1 ]
}

@test "already-isolated detection skips with the flag or either opt-out variable" {
  cd "$CLONE"
  run bash "$SI" isolated --no-isolate; [ "$status" -eq 0 ]
  WS_NO_ISOLATE=1 run bash "$SI" isolated; [ "$status" -eq 0 ]
  DRIVE_NO_ISOLATE=1 run bash "$SI" isolated; [ "$status" -eq 0 ]
  WS_NO_ISOLATE=0 run bash "$SI" isolated; [ "$status" -eq 1 ]
}

@test "outside a git repository is not isolated" {
  cd "$BATS_TEST_TMPDIR"
  run bash "$SI" isolated; [ "$status" -eq 1 ]
}

@test "autopilot dispatch forms both carry --no-isolate" {
  run grep -c -- "--no-isolate" "$REPO_ROOT/autopilot/SKILL.md"
  [ "$output" -ge 1 ]
  grep -q 'bare `/drive --auto-selected --no-isolate`' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q '/drive T<id> --auto-selected --no-isolate' "$REPO_ROOT/autopilot/SKILL.md"
}

@test "land, stage, claim, release and ipm call the helper on their write path" {
  for f in pr/verbs/land.md task/verbs/queue.md task/verbs/claim.md ipm/SKILL.md; do
    grep -q '_worktree/self-isolate.sh isolated' "$REPO_ROOT/$f"
    grep -q '_worktree/self-isolate.sh acquire' "$REPO_ROOT/$f"
    grep -q '_worktree/self-isolate.sh release' "$REPO_ROOT/$f"
  done
}

@test "drive passes --no-isolate to its internal stage, claim and land calls" {
  grep -q 'calls to `/task queue`, `/task claim` and `/pr land` pass `--no-isolate`' "$REPO_ROOT/drive/SKILL.md"
}

@test "release removes the empty branch acquire created (T20261216-360417)" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [[ "$output" == *"removed empty branch t1-demo"* ]]
  [ ! -d "$p" ]
  ! git -C "$CLONE" show-ref -q --verify refs/heads/t1-demo
}

@test "release keeps a branch that has a commit beyond the default branch" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  echo work > "$p/w.txt"; git -C "$p" add -A; git -C "$p" commit -qm w
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [[ "$output" != *"removed empty branch"* ]]
  git -C "$CLONE" show-ref -q --verify refs/heads/t1-demo
}

@test "release keeps an empty branch that was pushed" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 demo 2>/dev/null)"
  git -C "$p" push -q origin t1-demo
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  git -C "$CLONE" show-ref -q --verify refs/heads/t1-demo
}

@test "acquire leaves the last exclude line whole when it has no newline (T20261230-172672)" {
  printf 'secret.env' >"$CLONE/.git/info/exclude"
  cd "$CLONE"
  bash "$SI" acquire T1 demo >/dev/null 2>&1
  grep -qxF 'secret.env' .git/info/exclude
  grep -qxF '/.claude/worktrees/' .git/info/exclude
}

@test "release keeps a worktree folder that lost its .git file, with what is in it (T20261231-959746)" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 lost 2>/dev/null)"
  echo draft > "$p/draft.txt"
  mv "$p/.git" "$BATS_TEST_TMPDIR/lost-git-file"
  run env CCXP_TRASH_SH=/nonexistent bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept $p"* ]]
  [ -f "$p/draft.txt" ]
}

@test "release . from inside a clean worktree removes it (T20261231-959746)" {
  cd "$CLONE"
  p="$(bash "$SI" acquire T1 dot 2>/dev/null)"
  cd "$p"
  run bash "$SI" release .
  [ "$status" -eq 0 ]
  [ ! -e "$p" ]
}
