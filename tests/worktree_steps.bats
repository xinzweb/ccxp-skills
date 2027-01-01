#!/usr/bin/env bats
# The /task, /drive and ritual steps from a linked worktree (T20261230-160769). Temp repos only, offline.

load test_helper
bats_require_minimum_version 1.5.0
ID=T20000101-000001

setup() {
  isolate_claimant_state
  unset TASK_CLAIM_DIR TASK_CLAIM_SH THREADS_FILE
  export TASK_CLAIM_NO_WARN=1
  ORIGIN="$BATS_TEST_TMPDIR/origin.git" MAIN="$BATS_TEST_TMPDIR/main_clone.v2"
  make_fixture_repo "$MAIN" >/dev/null
  cd "$MAIN" || return 1
  MAIN="$(pwd -P)"
  mkdir -p dev/TODO
  printf -- '---\nstatus: Open\nclaimed_by:\n---\n\n# %s: thing\n' "$ID" >"dev/TODO/$ID-thing.md"
  git add -A && git commit -qm task && git branch -M main
  git init -q --bare -b main "$ORIGIN"
  git remote remove origin 2>/dev/null || true
  git remote add origin "$ORIGIN"
  git push -q -u origin main && git remote set-head origin main
  WT="$MAIN/.claude/worktrees/t1-x"
  git worktree add -q "$WT" -b t1-x
}

# advance: one more commit on origin's main, made by another clone
advance() {
  git clone -q "$ORIGIN" "$BATS_TEST_TMPDIR/peer"
  git_identity "$BATS_TEST_TMPDIR/peer"
  echo x >"$BATS_TEST_TMPDIR/peer/peer.sh" && git -C "$BATS_TEST_TMPDIR/peer" add peer.sh
  git -C "$BATS_TEST_TMPDIR/peer" commit -qm "peer work"
  git -C "$BATS_TEST_TMPDIR/peer" push -q origin main
}

@test "post-merge: from a linked worktree, with main checked out in the clone, lands on origin's main" {
  advance
  cd "$WT"
  run bash "$REPO_ROOT/drive/scripts/post-merge.sh"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ]
  git checkout -q -b t2-next   # the next branch is cut from the fresh base
  [ "$(git -C "$MAIN" symbolic-ref --short HEAD)" = main ]
  [ "$(git -C "$MAIN" log -1 --format=%s)" = task ]   # the other checkout is not written to
}

@test "post-merge: in the clone itself it switches to main and fast-forwards it" {
  git worktree remove "$WT"
  git checkout -q -b t3-feature
  advance
  run bash "$REPO_ROOT/drive/scripts/post-merge.sh"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(git symbolic-ref --short HEAD)" = main ]
  [ "$(git rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ]
}

@test "classify-change and verify-close measure against origin's main, not a stale local main" {
  advance
  cd "$WT"
  git fetch -q origin && git switch -q --detach origin/main
  mkdir -p src && echo x >src/a.sh
  git -C "$BATS_TEST_TMPDIR/peer" commit -q --allow-empty -m more
  run bash "$REPO_ROOT/drive/scripts/classify-change.sh"
  [ "$output" = empty ] || { echo "$output"; false; }
  echo doc >note.md && git add note.md && git commit -qm doc
  run bash "$REPO_ROOT/drive/scripts/classify-change.sh"
  [ "$output" = docs ] || { echo "$output"; false; }
}

@test "threads: a thread added in a worktree is seen from the clone, and outlives the worktree" {
  cd "$WT"
  bash "$REPO_ROOT/_threads/threads.sh" add T1 --channel C1 --ts 1.2 --type design --summary q >/dev/null
  cd "$MAIN"
  git worktree remove --force "$WT"
  run bash "$REPO_ROOT/_threads/threads.sh" list --unresolved
  [[ "$output" == T1* ]] || { echo "$output"; false; }
}

@test "journal compact runs in a linked worktree" {
  cd "$WT"
  run bash "$REPO_ROOT/_journal/compact.sh" 2026-04 --repo-root "$WT" --dry-run
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "memory dir: the repository's, from a subfolder or a worktree; every other character becomes -" {
  local home="$BATS_TEST_TMPDIR/profile" enc dir
  enc="${MAIN//[^a-zA-Z0-9]/-}"
  mkdir -p "$home/projects/$enc/memory" "$WT/sub_dir"
  for dir in "$MAIN" "$MAIN/dev" "$WT" "$WT/sub_dir"; do
    run bash "$REPO_ROOT/memory-to-skill/scripts/find-memory-dir.sh" --cwd "$dir" --claude-home "$home"
    [ "$status" -eq 0 ] || { echo "$dir: $output"; false; }
    [ "$output" = "$home/projects/$enc/memory" ]
  done
}

@test "held: the claims of every working tree of the clone, as origin's main has them" {
  local tc="$REPO_ROOT/_session/task_claim.sh" desk
  desk="$MAIN/.claude/worktrees/tclaim-desk"
  run --separate-stderr bash "$tc" held
  [ "$status" -eq 0 ] && [ -z "$output" ]
  bash "$REPO_ROOT/_worktree/self-isolate.sh" acquire claim desk >/dev/null 2>&1
  (cd "$desk" && bash "$tc" acquire "$ID" >/dev/null 2>&1 && git commit -qam claim && git push -q origin HEAD:main)
  run --separate-stderr bash "$tc" held
  [[ "$output" == "$ID"$'\t'"In Progress"$'\t'"$desk" ]] || { echo "$output"; false; }
  # the desk is gone, its claim is still this clone's
  git worktree remove --force "$desk"
  run --separate-stderr bash "$tc" held
  [[ "$output" == "$ID"* ]] || { echo "$output"; false; }
}

@test "claim from the clone's claim desk: the second claim frees the first" {
  local other=T20000101-000002 tc="$REPO_ROOT/_session/task_claim.sh" desk
  printf -- '---\nstatus: Open\nclaimed_by:\n---\n\n# %s: two\n' "$other" >"dev/TODO/$other-two.md"
  git add -A && git commit -qm two && git push -q origin main
  desk="$MAIN/.claude/worktrees/tclaim-desk"
  for id in "$ID" "$other"; do
    bash "$REPO_ROOT/_worktree/self-isolate.sh" acquire claim desk >/dev/null 2>&1
    (
      cd "$desk" && git fetch -q origin && git checkout -q -B "t${id#T}-claim" origin/main &&
        bash "$REPO_ROOT/drive/scripts/claim-pr.sh" "$id" >/dev/null 2>&1 && git push -q origin HEAD:main
    )
  done
  run --separate-stderr bash "$tc" held
  [[ "$output" == "$other"* && "$output" != *"$ID"* ]] || { echo "$output"; false; }
}

@test "stage after a revive names the moved task file and the parked path it left" {
  local parked="dev/PARKING/$ID-thing.md" how
  git worktree remove "$WT"
  for how in "git mv" mv; do
    mkdir -p dev/PARKING
    git mv "dev/TODO/$ID-thing.md" "$parked" && git commit -qm park
    mkdir -p dev/TODO
    $how "$parked" "dev/TODO/$ID-thing.md"
    run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$MAIN" "$ID"
    [ "$status" -eq 0 ] || { echo "$output"; false; }
    local paths; paths="$(printf '%s\n' "$output" | sed -n 's/^UNTRACKED=//p')"
    [[ "$paths" == *"dev/TODO/$ID-thing.md"* && "$paths" == *"$parked"* ]] || { echo "$how: $paths"; false; }
    # exactly what land.sh then does with them
    # shellcheck disable=SC2086
    git add -- dev/TODO/queue.md $paths && git commit -qm "stage $how" -- dev/TODO/queue.md $paths
    [ -z "$(git status --porcelain -- dev)" ] || { git status --porcelain; false; }
    git ls-files --error-unmatch "dev/TODO/$ID-thing.md" >/dev/null
    ! git ls-files --error-unmatch "$parked" >/dev/null 2>&1
    git rm -q dev/TODO/queue.md && git commit -qm reset
  done
}

@test "claim desk: every run starts at origin's main, so a task merged since is there" {
  local tc="$REPO_ROOT/_session/task_claim.sh" new=T20000101-000003 desk
  run --separate-stderr bash "$tc" desk
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  desk="$output"
  [ "$desk" = "$MAIN/.claude/worktrees/tclaim-desk" ]
  bash "$REPO_ROOT/_worktree/self-isolate.sh" release "$desk" >/dev/null 2>&1
  printf -- '---\nstatus: Open\nclaimed_by:\n---\n\n# %s: new\n' "$new" >"dev/TODO/$new-new.md"
  git add -A && git commit -qm new && git push -q origin main
  for _ in made-again reused; do
    run --separate-stderr bash "$tc" desk
    [ "$status" -eq 0 ] && [ -f "$desk/dev/TODO/$new-new.md" ] || { echo "$stderr"; false; }
    git commit -q --allow-empty -m more && git push -q origin main
  done
  [ "$(git -C "$desk" rev-parse HEAD)" != "$(git rev-parse origin/main)" ]
  run --separate-stderr bash "$tc" desk
  [ "$(git -C "$desk" rev-parse HEAD)" = "$(git rev-parse origin/main)" ]
}

@test "claim desk: uncommitted work there, or another live session, stops it with nothing moved" {
  local tc="$REPO_ROOT/_session/task_claim.sh" desk other
  desk="$(bash "$tc" desk 2>/dev/null)"
  git -C "$desk" checkout -q -b mine
  echo more >>"$desk/dev/TODO/$ID-thing.md"
  run --separate-stderr bash "$tc" desk
  [ "$status" -eq 1 ] && [[ "$stderr" == *"uncommitted"* ]] || { echo "$status $stderr"; false; }
  [ "$(git -C "$desk" symbolic-ref --short HEAD)" = mine ]
  git -C "$desk" checkout -q -- .
  sleep 60 >/dev/null 2>&1 3>&- &
  other=$!
  run --separate-stderr env LOCK_SELF_PID="$other" CLAUDE_CODE_SESSION_ID=other-session bash "$tc" desk
  kill "$other" 2>/dev/null || true
  [ "$status" -eq 4 ] && [[ "$output" == seat-held:* ]] || { echo "$status $output $stderr"; false; }
  [ "$(git -C "$desk" symbolic-ref --short HEAD)" = mine ]
}

@test "release: a parked task's claim can be released" {
  local tc="$REPO_ROOT/_session/task_claim.sh"
  mkdir -p dev/PARKING
  git mv "dev/TODO/$ID-thing.md" "dev/PARKING/$ID-thing.md"
  sed -i.bak 's/^claimed_by:.*/claimed_by: somebody/' "dev/PARKING/$ID-thing.md"
  run --separate-stderr bash "$tc" release "$ID" Parked
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  grep -qx 'claimed_by: ' "dev/PARKING/$ID-thing.md" || grep -qx 'claimed_by:' "dev/PARKING/$ID-thing.md"
}

@test "claim desk of another repo: the tree used to get there does not hold the claim or release branch" {
  local v entry desk
  for v in claim release; do
    ! grep -qE "work-root T<id> $v\b" "$REPO_ROOT/task/verbs/claim.md" || { echo "claim.md: the entry tree takes t<id>-$v"; false; }
  done
  grep -q 'active.sh work-root T<id> entry' "$REPO_ROOT/task/verbs/claim.md"
  entry="$(bash "$REPO_ROOT/_worktree/self-isolate.sh" acquire "$ID" entry 2>/dev/null)"
  desk="$(cd "$entry" && bash "$REPO_ROOT/_session/task_claim.sh" desk 2>/dev/null)"
  for v in claim release; do git -C "$desk" checkout -q -B "t${ID#T}-$v" origin/main; done
}
