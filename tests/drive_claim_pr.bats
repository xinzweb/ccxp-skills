#!/usr/bin/env bats
# Tests for drive/scripts/claim-pr.sh (T20261211-156876). Temp repo only, offline.

load test_helper
bats_require_minimum_version 1.5.0
CP="$REPO_ROOT/drive/scripts/claim-pr.sh"
TC="$REPO_ROOT/_session/task_claim.sh"
ID="T20000101-000001"
OTHER="T20000101-000002"

mk() { # <id> <status> [claimed_by]
  printf -- '---\nstatus: %s\nclaimed_by: %s\n---\n\n# %s\n\nBody.\n' "$2" "${3:-}" "$1" > "dev/TODO/$1-thing.md"
}

setup() {
  isolate_claimant_state
  unset TASK_CLAIM_DIR TASK_CLAIM_SH
  export TASK_CLAIM_NO_WARN=1
  HUB="$BATS_TEST_TMPDIR/hub"
  make_fixture_repo "$HUB" >/dev/null
  cd "$HUB"
  mk "$ID" Open
  git add -A && git commit -qm "task"
}

@test "claim-pr: usage errors exit 2" {
  run bash "$CP"; [ "$status" -eq 2 ]
  run bash "$CP" notanid; [ "$status" -eq 2 ]
  run bash "$CP" "$ID" --bogus; [ "$status" -eq 2 ]
  run bash "$CP" "$ID" --keep bad; [ "$status" -eq 2 ]
}

@test "claim-pr: unknown task leaves no commit" {
  head="$(git rev-parse HEAD)"
  run bash "$CP" T20000101-999999
  [ "$status" -eq 3 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
}

@test "claim-pr: branches, acquires and commits only the task file" {
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  [[ "$output" == *"claimed:$ID status=In Progress"* ]]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "t20000101-000001-claim" ]
  run git show --stat --format=%s HEAD
  [[ "$output" == *"chore(todo): claim $ID"* ]]
  [[ "$output" == *"dev/TODO/$ID-thing.md"* ]]
  git diff --quiet
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "claim-pr: a Design task keeps Design (status-preserve)" {
  mk "$ID" Design; git add -A; git commit -qm d
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  grep -q '^status: Design$' "dev/TODO/$ID-thing.md"
  grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "claim-pr: --status Design flips an Open task to Design" {
  run --separate-stderr bash "$CP" "$ID" --status Design
  [ "$status" -eq 0 ]
  grep -q '^status: Design$' "dev/TODO/$ID-thing.md"
}

@test "claim-pr: release-others edit rides along by default, --keep reverts it" {
  me="$(bash "$TC" claimant-id 2>/dev/null)"
  [ -n "$me" ]
  mk "$OTHER" "In Progress" "$me"; git add -A; git commit -qm o
  run --separate-stderr bash "$CP" "$ID" --no-branch --no-commit
  [ "$status" -eq 0 ]
  [[ "$output" == *"released:$OTHER"* ]]
  grep -q '^status: Open$' "dev/TODO/$OTHER-thing.md"
  git checkout -q -- . ; mk "$ID" Open; git checkout -q -- . 
  mk "$OTHER" "In Progress" "$me"; git add -A; git commit -qm o2 || true
  run --separate-stderr bash "$CP" "$ID" --keep "$OTHER"
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept:$OTHER"* ]]
  grep -q "^claimed_by: $me" "dev/TODO/$OTHER-thing.md"
  run git show --stat --format= HEAD
  [[ "$output" != *"$OTHER"* ]]
  [[ "$output" == *"$ID"* ]]
}

@test "claim-pr: a live claim by another session is never taken over" {
  mk "$ID" "In Progress" "cc1-otherhost:deadbeef"; git add -A; git commit -qm c
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$CP" "$ID" --no-branch
  [ "$status" -eq 4 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  grep -q 'claimed_by: cc1-otherhost:deadbeef' "dev/TODO/$ID-thing.md"
}

@test "claim-pr: --no-commit leaves the edit in the working tree" {
  head="$(git rev-parse HEAD)"
  run --separate-stderr bash "$CP" "$ID" --no-branch --no-commit
  [ "$status" -eq 0 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  ! git diff --quiet
}

@test "claim-pr: unknown task exits 3 before any branch is created" {
  run bash "$CP" T20000101-999999
  [ "$status" -eq 3 ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "claim-pr: other staged work is not swept into the claim commit" {
  echo x > other.txt; git add other.txt
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  run git show --stat --format= HEAD
  [[ "$output" != *other.txt* ]]
  git diff --cached --name-only | grep -q other.txt
}
