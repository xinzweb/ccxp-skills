#!/usr/bin/env bats
# No cleanup path removes a commit or file that exists nowhere else (T20261230-965472):
# /pr cleanup, /ccxp Phase 0, self-isolate release, and the clone removal of /autopilot off.
# Real local repositories: a bare origin, a clone, and server-side merges made the way GitHub
# makes them (refs/pull/<n>/head kept, head branch deleted). Only `gh` is a fake.

load test_helper

CB="$REPO_ROOT/cleanup-branch/scripts/cleanup-branch.sh"
SP="$REPO_ROOT/ccxp/scripts/sync-and-prune-branches.sh"
SI="$REPO_ROOT/_worktree/self-isolate.sh"
OH="$REPO_ROOT/_worktree/only-here.sh"

@test "the holder of a branch is named however long the worktree list is (T20261231-283962)" {
  run bash -c "set -euo pipefail; source '$OH'
    git() { printf 'worktree /w/first\nbranch refs/heads/b\n\n'; local i; for ((i = 0; i < 3000; i++)); do printf 'worktree /w/t%d\ndetached\n\n' \$i; done; }
    held=\"\$(oh_held . b)\"; echo \"\$held\""
  [ "$status" -eq 0 ]
  [ "$output" = "/w/first" ]
}

setup() {
  unset WS_NO_ISOLATE DRIVE_NO_ISOLATE
  export CCXP_TRASH_BIN=   # the mv mover, into the sandbox HOME's Trash: never the machine's own
  export GIT_AUTHOR_NAME=bats GIT_AUTHOR_EMAIL=bats@example.com
  export GIT_COMMITTER_NAME=bats GIT_COMMITTER_EMAIL=bats@example.com
  ORIGIN="$BATS_TEST_TMPDIR/ccxp-skills.git"
  CLONE="$BATS_TEST_TMPDIR/clone"
  git init -q --bare -b main "$ORIGIN"
  git clone -q "$ORIGIN" "$CLONE" 2>/dev/null; git_identity "$CLONE"
  git -C "$CLONE" checkout -q -b main 2>/dev/null || true
  commit "$CLONE" README.md init
  git -C "$CLONE" push -q -u origin main
  git -C "$CLONE" remote set-head origin main
  SERVER="$BATS_TEST_TMPDIR/server"
  git clone -q "$ORIGIN" "$SERVER"; git_identity "$SERVER"

  export FAKE_PRS="$BATS_TEST_TMPDIR/prs"; : > "$FAKE_PRS"
  export GH_SCRIPT="$BATS_TEST_TMPDIR/fake-gh"
  cat > "$GH_SCRIPT" <<'GH'
#!/usr/bin/env bash
# pr list --head <b> --state <s> ...: the merged pull requests recorded in $FAKE_PRS
[[ "${FAKE_GH_FAIL:-}" == 1 ]] && { echo "gh: not logged in" >&2; exit 4; }
head="" state="" search=""
while [[ $# -gt 0 ]]; do
  case "$1" in --head) head="$2"; shift 2 ;; --state) state="$2"; shift 2 ;; --search) search="$2"; shift 2 ;; *) shift ;; esac
done
[[ "$state" == merged ]] || { echo '[]'; exit 0; }
# a search by commit may name any pull request: the caller checks what each one holds
awk -v b="$head" -v s="$search" 'BEGIN{printf "["} $1==b || s!=""{printf "%s{\"number\":%s,\"headRefOid\":\"%s\",\"url\":\"https://example.test/pull/%s\"}", (n++?",":""), $2, $3, $2} END{print "]"}' "$FAKE_PRS"
GH
  chmod +x "$GH_SCRIPT"
}

commit() { # <repo> <file> <text> [message]
  printf '%s\n' "$3" > "$1/$2"; git -C "$1" add -- "$2"; git -C "$1" commit -qm "${4:-$3}"
}

branch_with_commit() { # <branch> <file>: in the clone, one commit, back on main
  git -C "$CLONE" checkout -q -b "$1"; commit "$CLONE" "$2" "$1 work"; git -C "$CLONE" checkout -q main
}

push_branch() { git -C "$CLONE" push -q -u origin "$1"; }

delete_remote_branch() { git -C "$ORIGIN" branch -q -D "$1"; }

# server_merge <branch> <n> squash|rebase: what "merge the pull request" leaves on GitHub
server_merge() {
  local b="$1" n="$2" how="$3" head
  git -C "$SERVER" fetch -q origin
  git -C "$SERVER" checkout -q main; git -C "$SERVER" merge -q --ff-only origin/main
  head="$(git -C "$SERVER" rev-parse "origin/$b")"
  git -C "$ORIGIN" update-ref "refs/pull/$n/head" "$head"
  if [[ "$how" == squash ]]; then
    git -C "$SERVER" merge -q --squash "$head" >/dev/null; git -C "$SERVER" commit -qm "$b (#$n)"
  else
    # another committer date: GitHub's rebased commits never have the branch's ids
    GIT_COMMITTER_DATE='2001-01-01T00:00:00 +0000' git -C "$SERVER" cherry-pick "main..$head" >/dev/null
  fi
  git -C "$SERVER" push -q origin main
  delete_remote_branch "$b"
  echo "$b $n $head" >> "$FAKE_PRS"
}

other_commit_on_main() {
  git -C "$SERVER" checkout -q main; git -C "$SERVER" pull -q --ff-only
  commit "$SERVER" colleague.txt "colleague work"; git -C "$SERVER" push -q origin main
}

has_branch() { git -C "$CLONE" show-ref -q --verify "refs/heads/$1"; }

# --- /ccxp Phase 0 ---------------------------------------------------------

@test "Phase 0: a gone branch with an unpushed commit survives, and one line says what" {
  branch_with_commit t1-feature f.txt
  git -C "$CLONE" push -q -u origin t1-feature
  git -C "$CLONE" checkout -q t1-feature; commit "$CLONE" g.txt "never pushed"
  delete_remote_branch t1-feature
  run bash "$SP" --repo "$CLONE" --skills-dir "$CLONE"
  [ "$status" -eq 0 ]
  has_branch t1-feature
  [ "$(git -C "$CLONE" log -1 --format=%s t1-feature)" = "never pushed" ]
  [[ "$output" == *"kept t1-feature: "*"only here"* ]]
}

@test "Phase 0: a gone branch merged by squash is still deleted, one held by a worktree does not stop it" {
  branch_with_commit held h.txt; push_branch held; server_merge held 1 squash
  git -C "$CLONE" worktree add -q "$BATS_TEST_TMPDIR/wt-held" held
  branch_with_commit shipped s.txt; push_branch shipped; server_merge shipped 2 squash
  other_commit_on_main
  run bash "$SP" --repo "$CLONE" --skills-dir "$CLONE"
  [ "$status" -eq 0 ]
  ! has_branch shipped
  has_branch held
  [[ "$output" == *"kept held: checked out in "*"wt-held"* ]]
  [[ "$output" == *"deleted 1 stale local branch"* ]]
}

@test "Phase 0: with origin unreachable nothing is deleted" {
  branch_with_commit shipped s.txt; push_branch shipped; server_merge shipped 2 squash
  git -C "$CLONE" fetch -q --prune
  mv "$ORIGIN" "$ORIGIN.away"
  run bash "$SP" --repo "$CLONE" --skills-dir "$CLONE"
  [ "$status" -ne 0 ]
  has_branch shipped
}

# --- /pr cleanup prune -----------------------------------------------------

@test "prune: a gone branch with an unpushed commit survives, in the dry run too" {
  branch_with_commit mine m.txt; push_branch mine
  git -C "$CLONE" checkout -q mine; commit "$CLONE" n.txt "never pushed"; git -C "$CLONE" checkout -q main
  delete_remote_branch mine
  cd "$CLONE"
  run bash "$CB" prune --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept mine: 1 commit(s) exist only here"*"never pushed"* ]] || [[ "$output" == *"kept mine: 2 commit(s) exist only here"*"never pushed"* ]]
  [[ "$output" != *"Would delete"* ]]
  run bash "$CB" prune
  [ "$status" -eq 0 ]
  has_branch mine
  [[ "$output" == *"kept mine: "*"only here"* ]]
  [[ "$output" == *"Deleted: 0 stale"* ]]
}

@test "prune: a mistyped dry run stops the command and deletes nothing" {
  branch_with_commit shipped s.txt; push_branch shipped; server_merge shipped 2 squash
  cd "$CLONE"
  for arg in -n --dryrun dry-run; do
    run bash "$CB" prune "$arg"
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown argument"* ]]
    has_branch shipped
  done
  run bash "$CB" prune --dry-run extra
  [ "$status" -eq 2 ]
  has_branch shipped
}

@test "prune: a branch held by another worktree is kept and the others are still deleted and counted" {
  branch_with_commit a-held a.txt; push_branch a-held; server_merge a-held 1 squash
  branch_with_commit b-free b.txt; push_branch b-free; server_merge b-free 2 rebase
  git -C "$CLONE" worktree add -q "$BATS_TEST_TMPDIR/wt-a" a-held
  cd "$CLONE"
  run bash "$CB" prune
  [ "$status" -eq 0 ]
  has_branch a-held
  ! has_branch b-free
  [[ "$output" == *"kept a-held: checked out in "*"wt-a"* ]]
  [[ "$output" == *"Deleted: 1 stale"* ]]
}

@test "prune: a branch whose pull request head the clone is behind is deleted" {
  branch_with_commit mine m.txt; push_branch mine
  git -C "$SERVER" fetch -q origin; git -C "$SERVER" checkout -q -b mine origin/mine
  commit "$SERVER" fix.txt "review fix"; git -C "$SERVER" push -q origin mine
  server_merge mine 3 squash
  cd "$CLONE"
  run bash "$CB" prune
  [ "$status" -eq 0 ]
  ! has_branch mine
}

# --- /pr cleanup (merged pull request sweep) --------------------------------

@test "sweep: squash- and rebase-merged branches are cleaned after main moved on" {
  branch_with_commit squashed a.txt; push_branch squashed; server_merge squashed 1 squash
  git -C "$CLONE" checkout -q -b rebased; commit "$CLONE" b.txt one; commit "$CLONE" c.txt two
  git -C "$CLONE" checkout -q main
  push_branch rebased; server_merge rebased 2 rebase
  other_commit_on_main
  cd "$CLONE"
  run bash "$CB"
  [ "$status" -eq 0 ]
  ! has_branch squashed
  ! has_branch rebased
  [[ "$output" != *"SKIPPED"* ]]
}

@test "sweep: a commit made after the merge keeps the branch" {
  branch_with_commit mine m.txt; push_branch mine; server_merge mine 1 squash
  git -C "$CLONE" checkout -q mine; commit "$CLONE" after.txt "after the merge"; git -C "$CLONE" checkout -q main
  cd "$CLONE"
  run bash "$CB" mine
  [ "$status" -eq 0 ]
  has_branch mine
  [[ "$output" == *"SKIPPED"*"only here"*"after the merge"* ]]
}

@test "sweep: a gh failure stops the command with gh's error, not 'no merged PR'" {
  branch_with_commit mine m.txt; push_branch mine; server_merge mine 1 squash
  cd "$CLONE"
  FAKE_GH_FAIL=1 run bash "$CB"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gh: not logged in"* ]]
  [[ "$output" != *"no merged PR"* ]]
  has_branch mine
}

@test "sweep: an unknown option or a branch that does not exist stops before anything runs" {
  branch_with_commit mine m.txt
  git -C "$CLONE" checkout -q mine
  cd "$CLONE"
  for arg in --dry-run prnue; do
    run bash "$CB" "$arg"
    [ "$status" -eq 2 ]
    [ "$(git branch --show-current)" = mine ]
  done
}

@test "sweep: a default branch called master works" {
  git -C "$ORIGIN" branch -q -m main master
  git -C "$CLONE" branch -q -m main master
  git -C "$CLONE" fetch -q --prune; git -C "$CLONE" branch -q -u origin/master master
  git -C "$CLONE" remote set-head origin master
  git -C "$CLONE" checkout -q -b mine; commit "$CLONE" m.txt mine; git -C "$CLONE" checkout -q master
  git -C "$CLONE" push -q origin mine:master
  echo "mine 1 $(git -C "$CLONE" rev-parse mine)" >> "$FAKE_PRS"
  cd "$CLONE"
  run bash "$CB"
  [ "$status" -eq 0 ]
  ! has_branch mine
  has_branch master
}

# --- self-isolate release ---------------------------------------------------

acquire() { cd "$CLONE" && bash "$SI" acquire T1 demo 2>/dev/null; }

@test "release: uncommitted and new files keep the worktree, and one line names them" {
  p="$(acquire)"
  echo edited >> "$p/README.md"; echo new > "$p/new.txt"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ -f "$p/new.txt" ]
  [[ "$output" == *"kept $p: "*"README.md"* ]] || [[ "$output" == *"ws_release: kept "*"new.txt"* ]]
}

@test "release: a commit on a detached HEAD keeps the worktree" {
  p="$(acquire)"
  git -C "$p" checkout -q --detach
  commit "$p" d.txt "detached work"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ -d "$p" ]
  [[ "$output" == *"kept "*"only here"*"detached work"* ]]
}

@test "release: a detached HEAD that was pushed and merged is released" {
  p="$(acquire)"
  git -C "$p" checkout -q --detach
  commit "$p" d.txt "pr fix"
  git -C "$p" push -q origin HEAD:refs/heads/prbranch
  server_merge prbranch 5 squash
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ ! -e "$p" ]
}

@test "release: a detached HEAD with origin unreachable keeps the worktree" {
  p="$(acquire)"
  git -C "$p" checkout -q --detach
  commit "$p" d.txt "maybe pushed"
  git -C "$p" push -q origin HEAD:refs/heads/prbranch
  mv "$ORIGIN" "$ORIGIN.away"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ -d "$p" ]
  [[ "$output" == *"kept "* ]]
}

@test "release: a git-ignored file goes to the Trash with the worktree, not deleted" {
  p="$(acquire)"
  echo 'local.conf' >> "$CLONE/.git/info/exclude"
  echo "only copy" > "$p/local.conf"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ ! -e "$p" ]
  [ -n "$(find "$HOME/.Trash" -name local.conf)" ]
  [ "$(git -C "$CLONE" worktree list | wc -l)" -eq 1 ]
}

# --- whole clones (/autopilot off) -------------------------------------------

mk_job_clone() { JOB="$BATS_TEST_TMPDIR/job"; git clone -q "$ORIGIN" "$JOB"; git_identity "$JOB"; }

@test "remove-clone: a clean, pushed clone goes to the Trash" {
  mk_job_clone
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 0 ]
  [ ! -e "$JOB" ]
  [ -n "$(find "$HOME/.Trash" -name README.md)" ]
}

@test "remove-clone: an unpushed commit on any branch keeps the clone" {
  mk_job_clone
  git -C "$JOB" checkout -q -b wip; commit "$JOB" w.txt "cycle work"; git -C "$JOB" checkout -q main
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]
  [ -d "$JOB" ]
  [[ "$output" == *"kept $JOB: "*"wip"*"only here"* ]]
}

@test "remove-clone: an untracked file, a stash or a detached commit each keep the clone" {
  mk_job_clone
  echo x > "$JOB/notes.txt"
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]; [[ "$output" == *"notes.txt"* ]]
  git -C "$JOB" add notes.txt; git -C "$JOB" stash -q
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]; [[ "$output" == *"stash"* ]]
  git -C "$JOB" stash drop -q
  git -C "$JOB" checkout -q --detach; commit "$JOB" d.txt "detached"
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]; [ -d "$JOB" ]; [[ "$output" == *"only here"* ]]
}

@test "remove-clone: origin unreachable keeps the clone" {
  mk_job_clone
  mv "$ORIGIN" "$ORIGIN.away"
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]
  [ -d "$JOB" ]
  [[ "$output" == *"cannot"* ]]
}

@test "remove-clone --aside: a kept leftover is renamed so a fresh clone can take its place" {
  mk_job_clone
  echo x > "$JOB/notes.txt"
  run bash "$OH" remove-clone --aside "$JOB"
  [ "$status" -eq 10 ]
  [ ! -e "$JOB" ]
  [ -f "$(echo "$JOB"-kept-*)/notes.txt" ]
  [[ "$output" == *"moved aside"*"$JOB-kept-"* ]]
}

@test "remove-clone: an unknown option stops the command and removes nothing" {
  mk_job_clone
  run bash "$OH" remove-clone --force "$JOB"
  [ "$status" -eq 2 ]
  [ -d "$JOB" ]
}

@test "autopilot removes no clone with rm: off and the leftover path use remove-clone" {
  ! grep -nE 'rm -r' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'only-here.sh remove-clone <' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'only-here.sh remove-clone --aside' "$REPO_ROOT/autopilot/SKILL.md"
}

# --- found by the review of the change ---------------------------------------

@test "prune: a local commit that differs only in indentation is not taken for the merged one" {
  git -C "$CLONE" checkout -q -b mine
  printf 'b()\n' > "$CLONE/code.py"; git -C "$CLONE" add code.py; git -C "$CLONE" commit -qm code
  git -C "$CLONE" checkout -q main
  push_branch mine; server_merge mine 1 squash
  git -C "$CLONE" checkout -q mine
  printf '    b()\n' > "$CLONE/code.py"; git -C "$CLONE" commit -qam code --amend
  git -C "$CLONE" checkout -q main
  cd "$CLONE"
  run bash "$CB" prune
  [ "$status" -eq 0 ]
  has_branch mine
}

@test "release: a detached HEAD that the merged pull request holds is released" {
  p="$(acquire)"
  git -C "$p" checkout -q --detach
  commit "$p" d.txt "pr fix"
  git -C "$p" push -q origin HEAD:refs/heads/prbranch
  git -C "$SERVER" fetch -q origin; git -C "$SERVER" checkout -q -b prbranch origin/prbranch
  commit "$SERVER" more.txt "one more on the pull request"; git -C "$SERVER" push -q origin prbranch
  server_merge prbranch 6 squash
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ ! -e "$p" ]
}

@test "release: an ignored file is trashed even when the user hides untracked files" {
  p="$(acquire)"
  git -C "$CLONE" config status.showUntrackedFiles no
  echo 'local.conf' >> "$CLONE/.git/info/exclude"
  echo "only copy" > "$p/local.conf"
  run bash "$SI" release "$p"
  [ "$status" -eq 0 ]
  [ -n "$(find "$HOME/.Trash" -name local.conf)" ]
}

@test "remove-clone: a nested repository recorded without .gitmodules does not keep a clean clone" {
  git -C "$SERVER" checkout -q main
  git -C "$SERVER" update-index --add --cacheinfo "160000,$(git -C "$SERVER" rev-parse HEAD),vendor"
  git -C "$SERVER" commit -qm gitlink; git -C "$SERVER" push -q origin main
  mk_job_clone
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 0 ]
  [ ! -e "$JOB" ]
}

# a submodule whose recorded commit moves after the clone was made
mk_submodule_clone() {
  SUB_ORIGIN="$BATS_TEST_TMPDIR/sub.git"; git init -q --bare -b main "$SUB_ORIGIN"
  git clone -q "$SUB_ORIGIN" "$BATS_TEST_TMPDIR/subw" 2>/dev/null; git_identity "$BATS_TEST_TMPDIR/subw"
  git -C "$BATS_TEST_TMPDIR/subw" checkout -q -b main
  commit "$BATS_TEST_TMPDIR/subw" s.txt one; git -C "$BATS_TEST_TMPDIR/subw" push -q origin main
  git -C "$SERVER" checkout -q main
  git -C "$SERVER" -c protocol.file.allow=always submodule --quiet add "$SUB_ORIGIN" lib
  git -C "$SERVER" commit -qm sub; git -C "$SERVER" push -q origin main
  JOB="$BATS_TEST_TMPDIR/job"
  git -c protocol.file.allow=always clone -q --recurse-submodules "$ORIGIN" "$JOB"; git_identity "$JOB"; git_identity "$JOB/lib"
  commit "$BATS_TEST_TMPDIR/subw" s.txt two; git -C "$BATS_TEST_TMPDIR/subw" push -q origin main
  git -C "$SERVER/lib" pull -q origin main; git -C "$SERVER" commit -qam bump; git -C "$SERVER" push -q origin main
  git -C "$JOB" pull -q --no-recurse-submodules
}

@test "remove-clone: a submodule left behind by a pull does not keep the clone" {
  mk_submodule_clone
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 0 ]
  [ ! -e "$JOB" ]
}

@test "remove-clone: an unpushed commit inside a submodule keeps the clone" {
  mk_submodule_clone
  commit "$JOB/lib" mine.txt "submodule work"
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]
  [ -d "$JOB" ]
  [[ "$output" == *"submodule"*"only here"* ]]
}

@test "Phase 0: run by a relative path on another repo" {
  branch_with_commit shipped s.txt; push_branch shipped; server_merge shipped 2 squash
  cd "$REPO_ROOT"
  run bash ccxp/scripts/sync-and-prune-branches.sh --repo "$CLONE" --skills-dir "$CLONE"
  [ "$status" -eq 0 ]
  ! has_branch shipped
}

@test "remove-clone: a submodule whose path git quotes is still asked about its unpushed commit" {
  mk_submodule_clone
  git -C "$JOB" -c protocol.file.allow=always submodule update -q   # level with the recorded commit, then renamed to an odd name
  git -C "$JOB" mv lib 'my"q'; git -C "$JOB" commit -qm rename; git -C "$JOB" push -q origin main
  commit "$JOB/my\"q" mine.txt "submodule work"
  run bash "$OH" remove-clone "$JOB"
  [ "$status" -eq 10 ]
  [ -d "$JOB" ]
}

@test "prune: a rebase-merged branch is still cleaned when the user forces colour" {
  branch_with_commit shipped s.txt; push_branch shipped; server_merge shipped 2 rebase
  git -C "$CLONE" config color.ui always
  : > "$FAKE_PRS"   # judged by the patches on the default branch alone
  git -C "$ORIGIN" update-ref -d refs/pull/2/head
  cd "$CLONE"
  run bash "$CB" prune
  [ "$status" -eq 0 ]
  ! has_branch shipped
}
