#!/usr/bin/env bats
# Tests for drive/scripts/release-claim-pr.sh (T20261215-145872). Fixture repo and a local bare origin only,
# offline: the gh wrapper is a stub, the git wrapper runs plain git against the local origin.

load test_helper
bats_require_minimum_version 1.5.0
RC="$REPO_ROOT/drive/scripts/release-claim-pr.sh"
CP="$REPO_ROOT/drive/scripts/claim-pr.sh"
TC="$REPO_ROOT/_session/task_claim.sh"
ID="T20000101-000001"
BR="t20000101-000001"

mk() { # <id> <status> [claimed_by]
  printf -- '---\nstatus: %s\nclaimed_by: %s\nclaimed_role: interactive\nclaimed_session: abc\nscheduled: 2000-01-01\n---\n\n# %s\n\nBody.\n' "$2" "${3:-}" "$1" > "dev/TODO/$1-thing.md"
}

push_branch() { # <name> <epoch>: a pushed branch whose only new commit is dated <epoch>
  git checkout -q -b "$1"
  echo x > "$1.txt"; git add "$1.txt"
  GIT_AUTHOR_DATE="$2 +0000" GIT_COMMITTER_DATE="$2 +0000" git commit -qm "work $1"
  git push -q origin "$1"
  git checkout -q main
  git branch -q -D "$1"
}

setup() {
  isolate_claimant_state
  unset TASK_CLAIM_DIR TASK_CLAIM_SH RELEASE_INFLIGHT_HOURS RELEASE_NOW GH_STUB_FAIL GH_STUB_PRS
  export TASK_CLAIM_NO_WARN=1
  HUB="$BATS_TEST_TMPDIR/hub"
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  make_fixture_repo "$HUB" >/dev/null
  git init -q --bare "$ORIGIN"
  cd "$HUB"
  git remote add origin "$ORIGIN"
  mk "$ID" Open
  git add -A && git commit -qm "task"
  git push -q origin main
  cat > "$BATS_TEST_TMPDIR/gh.sh" <<'STUB'
#!/usr/bin/env bash
[ "${GH_STUB_FAIL:-0}" = 1 ] && exit 1
printf '%s\n' "${GH_STUB_PRS:-[]}"
STUB
  cat > "$BATS_TEST_TMPDIR/git.sh" <<'STUB'
#!/usr/bin/env bash
exec git "$@"
STUB
  export GH_SH="$BATS_TEST_TMPDIR/gh.sh" GIT_SH="$BATS_TEST_TMPDIR/git.sh"
  touch "$BATS_TEST_TMPDIR/gh.sh"; chmod +x "$BATS_TEST_TMPDIR/gh.sh"
  touch "$BATS_TEST_TMPDIR/git.sh"; chmod +x "$BATS_TEST_TMPDIR/git.sh"
}

claim_it() { bash "$TC" acquire "$ID" >/dev/null 2>&1; git add -A; git commit -qm claimed; }

@test "release: usage errors exit 2, an unknown task exits 3 before any branch" {
  run bash "$RC"; [ "$status" -eq 2 ]
  run bash "$RC" notanid; [ "$status" -eq 2 ]
  run bash "$RC" "$ID" --bogus; [ "$status" -eq 2 ]
  run bash "$RC" T20000101-999999; [ "$status" -eq 3 ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "release: a claim of this clone is released on t<id>-release, In Progress goes back to Open" {
  claim_it
  grep -q '^status: In Progress$' "dev/TODO/$ID-thing.md"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "released:$ID status=Open" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$BR-release" ]
  run git show --stat --format=%s HEAD
  [[ "$output" == *"chore(todo): release claim $ID"* ]]
  [[ "$output" == *"dev/TODO/$ID-thing.md"* ]]
  git diff --quiet
  grep -q '^status: Open$' "dev/TODO/$ID-thing.md"
  run ! grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
  run ! grep -q '^claimed_role: .' "dev/TODO/$ID-thing.md"
  run ! grep -q '^claimed_session: .' "dev/TODO/$ID-thing.md"
}

@test "release: Design and Review keep their status, only the claim goes" {
  for st in Design Review; do
    git checkout -q main; git branch -q -D "$BR-release" 2>/dev/null || true
    mk "$ID" "$st"; git add -A; git commit -qm "st $st"
    bash "$TC" acquire "$ID" >/dev/null 2>&1
    # acquire hard-sets In Progress; put the status back the way claim-pr.sh's status-preserve does
    sed -i.bak "s/^status: .*/status: $st/" "dev/TODO/$ID-thing.md"; rm -f "dev/TODO/$ID-thing.md.bak"
    git add -A; git commit -qm "claimed $st"
    run --separate-stderr bash "$RC" "$ID"
    [ "$status" -eq 0 ]
    [ "$output" = "released:$ID status=$st" ]
    grep -q "^status: $st\$" "dev/TODO/$ID-thing.md"
    run ! grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
  done
}

@test "release: an unclaimed task has nothing to release, no branch, no commit" {
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "none:$ID" ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "release: the claim of another session is never touched, live or stale" {
  mk "$ID" "In Progress" "cc1-otherhost:deadbeef"; git add -A; git commit -qm c
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 4 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
  grep -q 'claimed_by: cc1-otherhost:deadbeef' "dev/TODO/$ID-thing.md"
}

@test "release: an open PR for the task keeps the claim (exit 10), nothing written" {
  claim_it
  export GH_STUB_PRS='[{"number":7,"headRefName":"t20000101-000001-impl"}]'
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID open PR #7 (t20000101-000001-impl)" ]]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "release: an open claim or release PR, or a PR of another task, does not hold the claim" {
  claim_it
  export GH_STUB_PRS='[{"number":7,"headRefName":"t20000101-000001-claim"},{"number":8,"headRefName":"t20000101-000001-release"},{"number":9,"headRefName":"t20000101-0000019-impl"},{"number":10,"headRefName":"t20000101-000002-impl"}]'
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "released:$ID status=Open" ]
}

@test "release: a pushed branch under 24 h old keeps the claim" {
  claim_it
  push_branch "$BR-impl" "$(date +%s)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID pushed branch $BR-impl under 24h old" ]]
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "release: a stale pushed branch (older than 24 h) does not hold the claim" {
  claim_it
  push_branch "$BR-impl" "$(( $(date +%s) - 3 * 86400 ))"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "released:$ID status=Open" ]
}

@test "release: a pushed claim branch and a bare t<digits> branch: only the bare one counts" {
  claim_it
  push_branch "$BR-claim" "$(date +%s)"
  run --separate-stderr bash "$RC" "$ID" --no-commit --no-branch
  [ "$status" -eq 0 ]
  git checkout -q -- .
  claim_it 2>/dev/null || true
  push_branch "$BR" "$(date +%s)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID pushed branch $BR under 24h old" ]]
}

@test "release: RELEASE_INFLIGHT_HOURS and RELEASE_NOW move the age bound" {
  claim_it
  push_branch "$BR-impl" "$(date +%s)"
  RELEASE_INFLIGHT_HOURS=1 RELEASE_NOW=$(( $(date +%s) + 7200 )) run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
}

@test "release: a gh failure keeps the claim, never a release on a guess" {
  claim_it
  export GH_STUB_FAIL=1
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID work in flight could not be read" ]]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "release: --no-commit leaves the edit in the working tree, --no-branch stays on the branch" {
  claim_it
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$RC" "$ID" --no-branch --no-commit
  [ "$status" -eq 0 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
  ! git diff --quiet
}

@test "release: other staged work is not swept into the release commit" {
  claim_it
  echo x > other.txt; git add other.txt
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  run git show --stat --format= HEAD
  [[ "$output" != *other.txt* ]]
  git diff --cached --name-only | grep -q other.txt
}

@test "release: claim then release returns the task to an unclaimed Open (round trip with claim-pr.sh)" {
  printf -- '---\nstatus: Open\n---\n\n# %s\n\nBody.\n' "$ID" > "dev/TODO/$ID-thing.md"
  git add -A; git commit -qm plain
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  git checkout -q main; git merge -q --ff-only "$BR-claim"
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  grep -q '^status: Open$' "dev/TODO/$ID-thing.md"
  run ! grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
  [ "$(bash "$TC" read "$ID" | cut -f2)" = "" ]
}

@test "release: a leftover local t<id>-release branch from an earlier cycle does not block the release" {
  claim_it
  git branch "$BR-release" main~1
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "released:$ID status=Open" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$BR-release" ]
}

@test "release: a failing ls-remote or fetch keeps the claim, never a release on a guess" {
  claim_it
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/gitfail.sh"
  chmod +x "$BATS_TEST_TMPDIR/gitfail.sh"
  GIT_SH="$BATS_TEST_TMPDIR/gitfail.sh" run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID work in flight could not be read" ]]
  # a fetch that fails after a branch was listed
  push_branch "$BR-impl" "$(( $(date +%s) - 3 * 86400 ))"
  cat > "$BATS_TEST_TMPDIR/gitfetchfail.sh" <<'STUB'
#!/usr/bin/env bash
[ "$1" = fetch ] && exit 1
exec git "$@"
STUB
  chmod +x "$BATS_TEST_TMPDIR/gitfetchfail.sh"
  GIT_SH="$BATS_TEST_TMPDIR/gitfetchfail.sh" run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID work in flight could not be read" ]]
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "release: a work branch whose slug ends in -claim or -release still holds the claim; only the exact names do not" {
  claim_it
  push_branch "$BR-drive-readiness-before-claim" "$(date +%s)"
  export GH_STUB_PRS='[{"number":7,"headRefName":"t20000101-000001-drive-readiness-before-claim"}]'
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID open PR #7 (t20000101-000001-drive-readiness-before-claim)" ]]
  export GH_STUB_PRS='[]'
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 10 ]
  [[ "$output" == "kept:$ID pushed branch $BR-drive-readiness-before-claim under 24h old" ]]
}

@test "release: the commit carries the Ccxp-Tool trailer so retro does not read it as a human commit" {
  claim_it
  run --separate-stderr bash "$RC" "$ID"
  [ "$status" -eq 0 ]
  run git log -1 --format=%B
  [[ "$output" == *$'\nCcxp-Tool: release-claim-pr.sh'* ]]
}
