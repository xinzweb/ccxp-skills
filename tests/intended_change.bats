#!/usr/bin/env bats
# A pull request holds exactly the change asked for (T20261230-380895): /pr land, the reclaim
# sweep, land.sh, /pr land's assess and the queue conflict resolver. Real local repositories:
# a bare origin, the user's clone, and a colleague's clone that moves main. Only `gh` is a fake.

load test_helper

SI="$REPO_ROOT/_worktree/self-isolate.sh"
LAND="$REPO_ROOT/_gh/land.sh"
PREP="$REPO_ROOT/gcpr/scripts/gcpr-prep.sh"
SWEEP="$REPO_ROOT/ccxp/scripts/reclaim-sweep-pr.sh"
REBASE="$REPO_ROOT/address-pr/scripts/rebase-pr.sh"

setup() {
  unset WS_NO_ISOLATE DRIVE_NO_ISOLATE CCXP_PEER_MODE
  export GIT_AUTHOR_NAME=bats GIT_AUTHOR_EMAIL=bats@example.com
  export GIT_COMMITTER_NAME=bats GIT_COMMITTER_EMAIL=bats@example.com
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  CLONE="$BATS_TEST_TMPDIR/clone"
  OTHER="$BATS_TEST_TMPDIR/colleague"
  git init -q --bare -b main "$ORIGIN"
  git clone -q "$ORIGIN" "$CLONE" 2>/dev/null; git_identity "$CLONE"
  git -C "$CLONE" checkout -q -b main 2>/dev/null || true
  mkdir -p "$CLONE/dev/TODO"
  printf 'one\ntwo\nthree\n' > "$CLONE/a.txt"
  queue T1 T2 T3 > "$CLONE/dev/TODO/queue.md"
  git -C "$CLONE" add -A; git -C "$CLONE" commit -qm init
  git -C "$CLONE" push -q -u origin main
  git -C "$CLONE" remote set-head origin main
  git clone -q "$ORIGIN" "$OTHER"; git_identity "$OTHER"

  export GH_LOG="$BATS_TEST_TMPDIR/gh.log"; : > "$GH_LOG"
  export FAKE_OPEN="$BATS_TEST_TMPDIR/open" FAKE_MERGED="$BATS_TEST_TMPDIR/merged"; : > "$FAKE_OPEN"; : > "$FAKE_MERGED"
  FAKE="$BATS_TEST_TMPDIR/fake-gh"
  cat > "$FAKE" <<'GH'
#!/usr/bin/env bash
# pr list: open numbers from $FAKE_OPEN ("branch n"), merged ones from $FAKE_MERGED ("branch n oid"); pr create: a URL
echo "$*" >> "$GH_LOG"
[[ "$1 $2" == "pr create" ]] && { echo "https://example.test/pull/42"; exit 0; }
head="" state=""
while [[ $# -gt 0 ]]; do
  case "$1" in --head) head="$2"; shift 2 ;; --state) state="$2"; shift 2 ;; *) shift ;; esac
done
case "$state" in
  open) awk -v b="$head" '$1==b{print $2}' "$FAKE_OPEN" ;;
  merged) awk -v b="$head" '$1==b{print $2, $3}' "$FAKE_MERGED" ;;
  *) awk -v b="$head" '$1==b{print $2}' "$FAKE_OPEN" "$FAKE_MERGED" ;;
esac
GH
  chmod +x "$FAKE"
  export LAND_GH="$FAKE" GCPR_GH="$FAKE"
}

# queue <id>...: a queue file with these tasks in this order
queue() {
  printf '# TODO Queue\n\nTop = highest priority.\n\n'
  local id; for id in "$@"; do printf -- '- [%s](%s.md): task %s\n' "T20000101-00000${id#T}" "$id" "$id"; done
}
ids() { sed -n 's/^- \[T20000101-00000\([0-9]\)\].*/\1/p' "$1" | tr -d '\n'; }

colleague() { # <file> <content>: one more commit on origin's main
  git -C "$OTHER" checkout -q main; git -C "$OTHER" pull -q --ff-only
  mkdir -p "$(dirname "$OTHER/$1")"; printf '%s\n' "$2" > "$OTHER/$1"
  git -C "$OTHER" add -A; git -C "$OTHER" commit -qm "colleague $1"; git -C "$OTHER" push -q origin main
}

# --- /pr land: the carry-over ------------------------------------------------

carry() { # <work dir var>: acquire the worktree and carry the clone's change into it
  cd "$CLONE"
  WORK="$(bash "$SI" acquire 20000101 land 2>/dev/null)"
  run bash "$SI" carry "$WORK" "$@"
}

@test "carry: from a clone one commit behind, only the local edit is staged" {
  colleague colleague.txt theirs
  printf 'ONE\ntwo\nthree\n' > "$CLONE/a.txt"
  carry
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" diff --cached --name-status)" = "M	a.txt" ]
  [ -f "$WORK/colleague.txt" ]
  [ "$(cat "$CLONE/a.txt")" = "$(printf 'ONE\ntwo\nthree')" ]
}

@test "carry: local commits, staged, unstaged and new files all come, a deletion too" {
  colleague colleague.txt theirs
  echo committed > "$CLONE/c.txt"; git -C "$CLONE" add c.txt; git -C "$CLONE" commit -qm c
  printf 'ONE\ntwo\nthree\n' > "$CLONE/a.txt"
  echo new > "$CLONE/new file.txt"
  git -C "$CLONE" rm -q dev/TODO/queue.md
  carry
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" -c core.quotePath=false diff --cached --name-status | sort)" = "$(printf 'A\tc.txt\nA\tnew file.txt\nD\tdev/TODO/queue.md\nM\ta.txt' | sort)" ]
  [ "$(git -C "$CLONE" diff --cached --name-only)" = dev/TODO/queue.md ]   # the clone's own index is untouched
}

@test "carry: a change that clashes with the fetched main is reported and the originals stay" {
  colleague a.txt colleagues-version
  echo mine > "$CLONE/a.txt"
  carry
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.txt"* ]]
  [ "$(cat "$CLONE/a.txt")" = mine ]
}

@test "carry: --since leaves out the commits a merged pull request already took" {
  git -C "$CLONE" checkout -q -b mine
  echo shipped > "$CLONE/s.txt"; git -C "$CLONE" add s.txt; git -C "$CLONE" commit -qm s
  head="$(git -C "$CLONE" rev-parse HEAD)"
  colleague s.txt shipped-then-edited
  echo more > "$CLONE/more.txt"
  carry --since "$head"
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" diff --cached --name-only)" = more.txt ]
}

@test "the land verb carries with the script, and only when a new branch is needed" {
  ! grep -q 'git diff origin/main' "$REPO_ROOT/pr/verbs/land.md"
  grep -q '_worktree/self-isolate.sh carry' "$REPO_ROOT/pr/verbs/land.md"
  grep -q 'assess` first' "$REPO_ROOT/pr/verbs/land.md"
}

# --- /pr land: assess --------------------------------------------------------

@test "assess: a branch whose pull request merged, with a new commit, is not handed to the old one" {
  git -C "$CLONE" checkout -q -b mine
  echo shipped > "$CLONE/s.txt"; git -C "$CLONE" add s.txt; git -C "$CLONE" commit -qm s
  old="$(git -C "$CLONE" rev-parse HEAD)"
  echo "mine 7 $old" >> "$FAKE_MERGED"
  cd "$CLONE"
  run bash "$PREP" assess
  [ "$status" -eq 3 ]
  [[ "$output" == *"STATE=clean-no-commits"* ]]; [[ "$output" == *"MERGED_PR=7"* ]]
  echo more > more.txt; git add more.txt; git commit -qm more
  run bash "$PREP" assess
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATE=ahead-no-pr"* ]]
  [[ "$output" == *"MERGED_PR=7"* ]]; [[ "$output" == *"MERGED_HEAD=$old"* ]]
}

@test "assess: an open pull request is named for committed and for uncommitted work" {
  git -C "$CLONE" checkout -q -b mine
  echo x > "$CLONE/x"; git -C "$CLONE" add x; git -C "$CLONE" commit -qm x
  echo "mine 9" >> "$FAKE_OPEN"
  cd "$CLONE"
  run bash "$PREP" assess
  [[ "$output" == *"STATE=ahead-pr:9"* ]]
  echo y >> x
  run bash "$PREP" assess
  [[ "$output" == *"STATE=dirty"* ]]; [[ "$output" == *"PR=9"* ]]
}

@test "assess: ahead is counted from the fetched default branch, not the local one" {
  git -C "$CLONE" commit -q --allow-empty -m unpushed
  cd "$CLONE"
  run bash "$PREP" assess
  [ "$status" -eq 0 ]
  [[ "$output" == *"AHEAD=1"* ]]
}

# --- the reclaim sweep -------------------------------------------------------

mk_sweep_stub() { # a sweep that frees T1: the claim logic has its own tests
  FAKESKILLS="$BATS_TEST_TMPDIR/skills"
  mkdir -p "$FAKESKILLS/_session" "$FAKESKILLS/_docs"
  cat > "$FAKESKILLS/_session/reclaim_sweep.sh" <<'STUB'
#!/usr/bin/env bash
f="${TASK_CLAIM_DIR:-dev/TODO}/T1.md"
grep -q '^status: In Progress' "$f" || exit 0
[ "${1:-}" != --apply ] || { sed 's/^status: In Progress/status: Open/' "$f" > "$f.tmp" && mv "$f.tmp" "$f"; }
echo "reclaimed T1"
STUB
  printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKESKILLS/_docs/lint-docs.sh"
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"; cp "$FAKE" "$BIN/gh"
  printf 'status: In Progress\nnote\n' > "$CLONE/dev/TODO/T1.md"
  printf 'status: Open\n' > "$CLONE/dev/TODO/T2.md"
  git -C "$CLONE" add -A; git -C "$CLONE" commit -qm tasks; git -C "$CLONE" push -q origin main
}

sweep() { cd "$CLONE"; SKILLS_ROOT="$FAKESKILLS" PATH="$BIN:$PATH" run bash "$SWEEP"; }
swept_branch() { git -C "$ORIGIN" for-each-ref --format='%(refname:short)' 'refs/heads/chore/reclaim-sweep-*'; }

@test "sweep: the owner's edit and draft in dev/TODO are not committed" {
  mk_sweep_stub
  echo "owner's edit" >> "$CLONE/dev/TODO/T2.md"
  echo "draft" > "$CLONE/dev/TODO/T3.md"
  git -C "$CLONE" checkout -q -b feature; git -C "$CLONE" commit -q --allow-empty -m "unpushed work"
  sweep
  [ "$status" -eq 0 ]
  b="$(swept_branch)"
  [ "$(git -C "$ORIGIN" diff --name-only main "$b")" = dev/TODO/T1.md ]
  [ "$(git -C "$ORIGIN" rev-list --count "main..$b")" = 1 ]
  [ "$(git -C "$CLONE" branch --show-current)" = feature ]
  grep -q "owner's edit" "$CLONE/dev/TODO/T2.md"; [ -f "$CLONE/dev/TODO/T3.md" ]
  git -C "$CLONE" diff --cached --quiet
}

@test "sweep: a task file the owner is editing is left as it is; the PR holds only the release" {
  mk_sweep_stub
  echo "owner's edit" >> "$CLONE/dev/TODO/T1.md"
  before="$(cat "$CLONE/dev/TODO/T1.md")"
  sweep
  [ "$status" -eq 0 ]
  [ "$(cat "$CLONE/dev/TODO/T1.md")" = "$before" ]
  [ "$(git -C "$ORIGIN" show "$(swept_branch):dev/TODO/T1.md")" = "$(printf 'status: Open\nnote')" ]
  [ "$(git -C "$CLONE" branch --show-current)" = main ]
  [ "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" = 1 ]
}

# --- land.sh -----------------------------------------------------------------

land() { cd "$CLONE"; run bash "$LAND" --branch docs/q --message m --title T -- "$@"; }

@test "land.sh: from a feature branch with unpushed work, the PR holds only the listed change" {
  git -C "$CLONE" checkout -q -b feature
  echo code > "$CLONE/code.sh"; git -C "$CLONE" add code.sh; git -C "$CLONE" commit -qm "unreviewed work"
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  colleague colleague.txt theirs
  land dev/TODO/queue.md
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" diff --name-only main docs/q)" = dev/TODO/queue.md ]
  [ "$(git -C "$ORIGIN" rev-list --count main..docs/q)" = 1 ]
  [ "$(git -C "$ORIGIN" rev-parse docs/q~1)" = "$(git -C "$ORIGIN" rev-parse main)" ]
}

@test "land.sh: refuses when the listed file changed on the base since the clone read it" {
  colleague dev/TODO/queue.md "their queue"
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  land dev/TODO/queue.md
  [ "$status" -ne 0 ]
  [ -z "$(git -C "$ORIGIN" branch --list docs/q)" ]
  [ "$(git -C "$CLONE" branch --show-current)" = main ]
  [ "$(ids "$CLONE/dev/TODO/queue.md")" = 213 ]
}

@test "land.sh: refuses when the branch it is told to use holds other commits" {
  git -C "$CLONE" checkout -q -b docs/q
  echo code > "$CLONE/code.sh"; git -C "$CLONE" add code.sh; git -C "$CLONE" commit -qm other
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  land dev/TODO/queue.md
  [ "$status" -ne 0 ]
  [[ "$output" == *"other"* ]]
  [ -z "$(git -C "$ORIGIN" branch --list docs/q)" ]
  [ -z "$(grep 'pr create' "$GH_LOG" || true)" ]
}

@test "bottom.md branches off the fetched main before it edits the queue" {
  grep -q 'git checkout -b "$BRANCH" origin/main' "$REPO_ROOT/task/verbs/bottom.md"
}

# --- the queue conflict resolver ---------------------------------------------

# pr_and_main "<PR's order>" "<main's order>": branch pr reorders the queue, main does too
pr_and_main() {
  git -C "$CLONE" checkout -q -b pr
  # shellcheck disable=SC2086
  queue $1 > "$CLONE/dev/TODO/queue.md"; git -C "$CLONE" commit -qam "pr queue"
  # shellcheck disable=SC2086
  colleague dev/TODO/queue.md "$(queue $2)"
  cd "$CLONE"
}
merged_ids() { ids "$CLONE/dev/TODO/queue.md"; }

@test "rebase: the PR's reorder is kept when main added a task, and a closed task stays closed" {
  pr_and_main "T3 T1 T2" "T1 T2 T3 T4"
  run bash "$REBASE"
  [ "$status" -eq 0 ]; [ "$output" = rebased-queue ]
  [ "$(merged_ids)" = 3124 ]
}

@test "rebase: main closed a task the PR moved: it stays closed, the rest keeps the PR's order" {
  pr_and_main "T3 T2 T1" "T1 T2 T4"
  run bash "$REBASE"
  [ "$status" -eq 0 ]
  [ "$(merged_ids)" = 214 ]
}

@test "rebase: a task the PR put at the top stays at the top" {
  pr_and_main "T9 T1 T2 T3" "T1 T2 T3 T4"
  run bash "$REBASE"
  [ "$status" -eq 0 ]
  [ "$(merged_ids)" = 91234 ]
}

@test "rebase: a task main reordered stays where main put it when the PR only added one" {
  pr_and_main "T1 T2 T3 T4" "T3 T2 T1"
  run bash "$REBASE"
  [ "$status" -eq 0 ]
  [ "$(merged_ids)" = 3214 ] || [ "$(merged_ids)" = 3421 ]
}

@test "rebase: two different reorders are not merged by guess: it says so and restores the tree" {
  pr_and_main "T3 T1 T2" "T2 T1 T3"
  head="$(git rev-parse HEAD)"
  run bash "$REBASE"
  [ "$status" -eq 20 ]
  [[ "$output" == *"conflict-other: dev/TODO/queue.md"* ]]; [[ "$output" == *"order"* ]]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ -z "$(git status --porcelain)" ]
}

@test "rebase: a PR for a release branch is rebased onto that branch, and the verb says so" {
  git -C "$OTHER" checkout -q -b release; echo r > "$OTHER/r.txt"; git -C "$OTHER" add r.txt; git -C "$OTHER" commit -qm r
  git -C "$OTHER" push -q origin release
  git -C "$CLONE" fetch -q; git -C "$CLONE" checkout -q -b fix origin/release
  echo f > "$CLONE/f.txt"; git -C "$CLONE" add f.txt; git -C "$CLONE" commit -qm f
  colleague main-only.txt m
  git -C "$OTHER" checkout -q release; echo r2 > "$OTHER/r2.txt"; git -C "$OTHER" add r2.txt; git -C "$OTHER" commit -qm r2; git -C "$OTHER" push -q origin release
  cd "$CLONE"
  run bash "$REBASE" release
  [ "$status" -eq 0 ]
  [ ! -e main-only.txt ]; [ -e r2.txt ]
  grep -q 'rebase-pr.sh <baseRefName>' "$REPO_ROOT/pr/verbs/address.md"
}

@test "queue-merge.py: one task's line changed differently on both sides is not guessed" {
  queue T1 > "$BATS_TEST_TMPDIR/base"
  sed 's/task T1/theirs/' "$BATS_TEST_TMPDIR/base" > "$BATS_TEST_TMPDIR/theirs"
  sed 's/task T1/ours/' "$BATS_TEST_TMPDIR/base" > "$BATS_TEST_TMPDIR/ours"
  run python3 -I "$REPO_ROOT/address-pr/scripts/queue-merge.py" "$BATS_TEST_TMPDIR/base" "$BATS_TEST_TMPDIR/ours" "$BATS_TEST_TMPDIR/theirs"
  [ "$status" -eq 3 ]
  [[ "$output" == *"T20000101-000001"* ]]
}

# --- the independent review's cases ------------------------------------------

@test "carry: an edit in the same second as the last add is not lost" {
  git -C "$CLONE" config core.trustctime false
  touch -t 202001010000 "$CLONE/a.txt"; git -C "$CLONE" add a.txt; git -C "$CLONE" update-index --really-refresh >/dev/null
  touch -t 202001010000 "$CLONE/.git/index"
  printf 'ONE\ntwo\nthree\n' > "$CLONE/a.txt"; touch -t 202001010000 "$CLONE/a.txt"
  carry
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" diff --cached --name-only)" = a.txt ]
}

@test "carry: --since after main was merged into the old branch brings only the user's own change" {
  git -C "$CLONE" checkout -q -b mine
  echo shipped > "$CLONE/s.txt"; git -C "$CLONE" add s.txt; git -C "$CLONE" commit -qm s
  head="$(git -C "$CLONE" rev-parse HEAD)"
  colleague s.txt shipped
  colleague unrelated.txt theirs
  git -C "$CLONE" fetch -q; git -C "$CLONE" merge -q --no-edit origin/main
  echo more > "$CLONE/more.txt"
  git -C "$OTHER" rm -q unrelated.txt; git -C "$OTHER" commit -qm revert; git -C "$OTHER" push -q origin main
  carry --since "$head"
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" diff --cached --name-only)" = more.txt ]
}

@test "carry: an unfinished merge is not carried with its markers" {
  git -C "$CLONE" checkout -q -b mine
  echo mine > "$CLONE/a.txt"; git -C "$CLONE" commit -qam m
  colleague a.txt theirs
  git -C "$CLONE" fetch -q; git -C "$CLONE" merge -q origin/main >/dev/null 2>&1 || true
  carry
  [ "$status" -eq 2 ]
  [ -z "$(git -C "$WORK" status --porcelain)" ]
}

@test "land verb: the merged-PR route and the carried commits are still pushed" {
  # one mechanism for leaving a merged branch: carry, never a rebase that replays merged history
  grep -q 'With `MERGED_PR=`, always acquire and carry' "$REPO_ROOT/pr/verbs/land.md"
  ! grep -q 'git rebase\|git cherry-pick <MERGED_HEAD>' "$REPO_ROOT/pr/verbs/land.md"
  grep -q 'run `assess` again in `$WORK`' "$REPO_ROOT/pr/verbs/land.md"
  grep -q 'On the default branch, make the branch first' "$REPO_ROOT/pr/verbs/land.md"
}

@test "land.sh: a removed file that changed on the base is not quietly brought back" {
  colleague a.txt theirs
  mv "$CLONE/a.txt" "$CLONE/b.txt"
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  land a.txt dev/TODO/queue.md
  [ "$status" -ne 0 ]
  [ ! -e "$CLONE/a.txt" ]
  [ -z "$(git -C "$ORIGIN" branch --list docs/q)" ]
}

@test "land.sh: a new branch made from a feature branch is rebuilt from the base, the commits stay there" {
  git -C "$CLONE" checkout -q -b feature
  echo code > "$CLONE/code.sh"; git -C "$CLONE" add code.sh; git -C "$CLONE" commit -qm "unreviewed work"
  tip="$(git -C "$CLONE" rev-parse feature)"
  git -C "$CLONE" checkout -q -b docs/q
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  land dev/TODO/queue.md
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" diff --name-only main docs/q)" = dev/TODO/queue.md ]
  [ "$(git -C "$CLONE" rev-parse feature)" = "$tip" ]
}

@test "assess: the owner of origin decides whose pull request it is" {
  # a fake gh that really applies --jq: #5 is a stranger's fork, #6 is ours from our own fork
  cat > "$FAKE" <<'GH'
#!/usr/bin/env bash
jqx=""; state=""
while [[ $# -gt 0 ]]; do
  case "$1" in --jq) jqx="$2"; shift 2 ;; --state) state="$2"; shift 2 ;; *) shift ;; esac
done
[[ "$state" == open ]] || exit 0
jq -r "$jqx" "$FAKE_OPEN"
GH
  git -C "$CLONE" checkout -q -b mine
  echo x > "$CLONE/x"; git -C "$CLONE" add x; git -C "$CLONE" commit -qm x
  git -C "$CLONE" remote set-url origin https://example.test/Me/repo.git
  git -C "$CLONE" config url."$ORIGIN".insteadOf https://example.test/Me/repo.git
  cd "$CLONE"
  echo '[{"number":5,"isCrossRepository":true,"headRepositoryOwner":{"login":"stranger"}}]' > "$FAKE_OPEN"
  run bash "$PREP" assess
  [[ "$output" == *"STATE=ahead-no-pr"* ]]
  echo '[{"number":6,"isCrossRepository":true,"headRepositoryOwner":{"login":"me"}}]' > "$FAKE_OPEN"
  run bash "$PREP" assess
  [[ "$output" == *"STATE=ahead-pr:6"* ]]
  # in a fork clone a same-named branch of the upstream repository is a stranger's too
  echo '[{"number":7,"isCrossRepository":false,"headRepositoryOwner":{"login":"upstream"}}]' > "$FAKE_OPEN"
  run bash "$PREP" assess
  [[ "$output" == *"STATE=ahead-no-pr"* ]]
}

@test "sweep: a claim this clone has not seen yet is left alone" {
  mk_sweep_stub
  cat > "$FAKESKILLS/_session/reclaim_sweep.sh" <<'STUB'
#!/usr/bin/env bash
for f in "${TASK_CLAIM_DIR:-dev/TODO}"/T*.md; do
  grep -q '^status: In Progress' "$f" || continue
  [ "${1:-}" != --apply ] || { sed 's/^status: In Progress/status: Open/' "$f" > "$f.tmp" && mv "$f.tmp" "$f"; }
  n="${f##*/}"; echo "reclaimed ${n%.md} — dead"
done
STUB
  colleague dev/TODO/T2.md "$(printf 'status: In Progress\nclaimed_by: someone-new')"
  sweep
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" diff --name-only main "$(swept_branch)")" = dev/TODO/T1.md ]
  [[ "$output" == *"reclaimed T1 "* ]]; [[ "$output" != *"reclaimed T2 "* ]]
}

@test "rebase: a note main added does not make the PR's move look like two orders" {
  git -C "$CLONE" checkout -q -b pr
  queue T3 T1 T2 > "$CLONE/dev/TODO/queue.md"; git -C "$CLONE" commit -qam "pr queue"
  cd "$CLONE"
  git -C "$OTHER" checkout -q main
  { printf '# TODO Queue\n\nTop = highest priority.\n\nA note.\n\n'; queue T1 T2 T3 | sed -n '/^- /p'; } > "$OTHER/dev/TODO/queue.md"
  git -C "$OTHER" commit -qam note; git -C "$OTHER" push -q origin main
  run bash "$REBASE"
  [ "$status" -eq 0 ]
  [ "$(merged_ids)" = 312 ]
  grep -q '^A note.$' "$CLONE/dev/TODO/queue.md"
}

@test "sweep: a task file with an unusual name does not stop the sweep" {
  mk_sweep_stub
  cat > "$FAKESKILLS/_session/reclaim_sweep.sh" <<'STUB'
#!/usr/bin/env bash
for f in "${TASK_CLAIM_DIR:-dev/TODO}"/T*.md; do
  grep -q '^status: In Progress' "$f" || continue
  [ "${1:-}" != --apply ] || { sed 's/^status: In Progress/status: Open/' "$f" > "$f.tmp" && mv "$f.tmp" "$f"; }
  n="${f##*/}"; echo "reclaimed ${n%.md} — dead"
done
STUB
  git -C "$CLONE" mv dev/TODO/T1.md "dev/TODO/T1-caf\"é.md"
  git -C "$CLONE" commit -qm rename; git -C "$CLONE" push -q origin main
  sweep
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" -c core.quotePath=false diff --name-only main "$(swept_branch)")" != "" ]
  [ "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" = 1 ]
}

@test "land.sh: a folder is landed though another file in it changed on the base" {
  colleague dev/TODO/T7.md theirs
  echo mine > "$CLONE/dev/TODO/T8.md"
  queue T2 T1 T3 > "$CLONE/dev/TODO/queue.md"
  land dev/TODO
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" diff --name-only main docs/q | sort)" = "$(printf 'dev/TODO/T8.md\ndev/TODO/queue.md' | sort)" ]
}

@test "queue-merge.py: a note main added leaves the blank lines of the other sections alone" {
  d="$BATS_TEST_TMPDIR"
  printf '# Q\n\n- [T1](a): 1\n- [T2](b): 2\n\n## Now\n\n- [T3](c): 3\n' > "$d/base"
  printf '# Q\n\nA note.\n\n- [T1](a): 1\n- [T2](b): 2\n\n## Now\n\n- [T3](c): 3\n' > "$d/ours"
  printf '# Q\n\n- [T2](b): 2\n- [T1](a): 1\n\n## Now\n\n- [T3](c): 3\n' > "$d/theirs"
  run python3 -I "$REPO_ROOT/address-pr/scripts/queue-merge.py" "$d/base" "$d/ours" "$d/theirs"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '# Q\n\nA note.\n\n- [T2](b): 2\n- [T1](a): 1\n\n## Now\n\n- [T3](c): 3')" ]
}

@test "queue-merge.py: a new section the PR added at the end keeps its own order" {
  d="$BATS_TEST_TMPDIR"
  printf '# Q\n\n- [T1](a): 1\n' > "$d/base"
  printf '# Q\n\n- [T1](a): 1\n- [T2](b): 2\n' > "$d/ours"
  printf '# Q\n\n- [T1](a): 1\n\n## Later\n\n- [T3](c): 3\n' > "$d/theirs"
  run python3 -I "$REPO_ROOT/address-pr/scripts/queue-merge.py" "$d/base" "$d/ours" "$d/theirs"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '# Q\n\n- [T1](a): 1\n- [T2](b): 2\n\n## Later\n\n- [T3](c): 3')" ]
}
