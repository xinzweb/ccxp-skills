#!/usr/bin/env bats
# Tests for drive/scripts/claim-pr.sh (T20261211-156876). Temp repo only, offline.

load test_helper
load address_pr_gh_repo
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

# --- --ready-check: no claim for a task that cannot move (T20261215-145872) ---------------------

blocked() { # a task that waits on an open dependency
  mk "$OTHER" Open
  printf -- '---\nstatus: Open\ndepends_on: [%s]\nclaimed_by:\n---\n\n# %s\n\nBody.\n' "$OTHER" "$ID" > "dev/TODO/$ID-thing.md"
  git add -A; git commit -qm blocked
}

@test "claim-pr --ready-check: a blocked task under --auto-selected makes no claim, no branch, no commit" {
  blocked
  head="$(git rev-parse HEAD)"
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check --auto-selected
  [ "$status" -eq 5 ]
  [[ "$output" == "not-ready: depends on $OTHER"* ]]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
  [ -z "$(git branch --list 't2000*')" ]
  git diff --quiet
  run ! grep -q '^claimed_by: .' "dev/TODO/$ID-thing.md"
}

@test "claim-pr --ready-check: a typed run on a blocked task claims only with real work to push" {
  blocked
  head="$(git rev-parse HEAD)"
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check
  [ "$status" -eq 5 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check --work-to-push
  [ "$status" -eq 0 ]
  [[ "$output" == *"claimed:$ID status=In Progress"* ]]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "t20000101-000001-claim" ]
}

@test "claim-pr --ready-check: --auto-selected wins over --work-to-push" {
  blocked
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check --auto-selected --work-to-push
  [ "$status" -eq 5 ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "claim-pr --ready-check: a ready task claims as before" {
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check --auto-selected
  [ "$status" -eq 0 ]
  [[ "$output" == *"claimed:$ID status=In Progress"* ]]
}

@test "claim-pr --ready-check: an unknown task is exit 3, no branch" {
  TASK_READY_NO_NET=1 run bash "$CP" T20000101-999999 --ready-check
  [ "$status" -eq 3 ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "claim-pr: without --ready-check a blocked task is still claimed (other callers unchanged)" {
  blocked
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  [[ "$output" == *"claimed:$ID status=In Progress"* ]]
}

@test "claim-pr: --auto-selected and --work-to-push without --ready-check are usage errors" {
  run bash "$CP" "$ID" --auto-selected; [ "$status" -eq 2 ]
  run bash "$CP" "$ID" --work-to-push; [ "$status" -eq 2 ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "claim-pr --ready-check: --work-to-push never overrides a live claim of another session" {
  printf -- '---\nstatus: In Progress\nclaimed_by: cc1-otherhost:deadbeef\n---\n\n# %s\n\nBody.\n' "$ID" > "dev/TODO/$ID-thing.md"
  git add -A; git commit -qm c
  head="$(git rev-parse HEAD)"
  TASK_READY_NO_NET=1 run --separate-stderr bash "$CP" "$ID" --ready-check --work-to-push
  [ "$status" -eq 5 ]
  [[ "$output" == "not-ready: claimed by a live session"* ]]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
  [ -z "$(git branch --list 't2000*')" ]
}

@test "claim-pr --ready-check: a readiness script that crashes without a verdict is exit 4, nothing written" {
  blocked
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/crash.sh"
  head="$(git rev-parse HEAD)"
  TASK_READY_SH="$BATS_TEST_TMPDIR/crash.sh" run --separate-stderr bash "$CP" "$ID" --ready-check --work-to-push
  [ "$status" -eq 4 ]
  [ "$(git rev-parse HEAD)" = "$head" ]
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ]
}

@test "claim-pr: the commit carries the Ccxp-Tool trailer so retro does not read it as a human commit" {
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ]
  run git log -1 --format=%B
  [[ "$output" == *$'\nCcxp-Tool: claim-pr.sh'* ]]
}

# stale_hub <pre-status>: $ID held by another machine's clone since long ago, $OTHER held by this one
stale_hub() {
  OLD=cc1-00000000:aaaaaaaaaaaaaaaa
  ME="$(bash "$TC" claimant-id 2>/dev/null)"
  mk "$ID" "$1" "$OLD"; mk "$OTHER" "In Progress" "$ME"
  git add -A
  GIT_AUTHOR_DATE=2000-01-01T00:00:00Z GIT_COMMITTER_DATE=2000-01-01T00:00:00Z git commit -qm "old claims"
}

# gate_admits: claim-takeover.sh over the claim branch as it stands, offline gh
gate_admits() {
  local root sha=1111111111111111111111111111111111111111 task="dev/TODO/$ID-thing.md" n
  root="$(space_skills_root)"; fake_repo_gh
  mkdir -p "$RFX/contents/main/dev/TODO" "$RFX/contents/$sha/dev/TODO"
  git show "main:$task" > "$RFX/contents/main/$task"
  git show "HEAD:$task" > "$RFX/contents/$sha/$task"
  n="$(git diff --name-only main HEAD | wc -l | tr -d ' ')"
  jq -n --arg s "$sha" --argjson n "$n" '{author:{login:"me"},headRefOid:$s,baseRefName:"main",changedFiles:$n}' > "$RFX/pr.json"
  git diff --name-only main HEAD | jq -R '{filename:.,status:"modified"}' | jq -s . > "$RFX/files.json"
  echo '[]' > "$RFX/commits.json"; echo '[]' > "$RFX/runs.json"; echo '[]' > "$RFX/prs.json"
  bash "$root/address-pr/scripts/claim-takeover.sh" 12 "$ID" "$OLD" "$sha"
}

@test "claim-pr: a takeover of a stale claim while holding another task is a PR the gate admits (T20261230-160769)" {
  stale_hub "In Progress"
  run --separate-stderr bash "$CP" "$ID"
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  [ "$(git diff --name-only main HEAD)" = "dev/TODO/$ID-thing.md" ] || { git diff --name-only main HEAD; false; }
  [[ "$output" == *"reclaimed:$ID from=$OLD"* ]]
  [[ "$output" == *"still-held:$OTHER"* ]]
  git log -1 --format=%B | grep -q "reclaimed from $OLD"
  grep -q "^claimed_by: $ME" "dev/TODO/$OTHER-thing.md"
  run gate_admits
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "claim-pr: a takeover keeps In Progress when --status Design is asked; a second run stays one file" {
  stale_hub "In Progress"
  run --separate-stderr bash "$CP" "$ID" --status Design
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  grep -q '^status: In Progress$' "dev/TODO/$ID-thing.md"
  run --separate-stderr bash "$CP" "$ID"
  [ "$(git diff --name-only main HEAD)" = "dev/TODO/$ID-thing.md" ]
  run gate_admits
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "claim-pr: --keep leaves the kept task's uncommitted lines in it (T20261230-172672)" {
  me="$(bash "$TC" claimant-id 2>/dev/null)"
  mk "$OTHER" "In Progress" "$me"; git add -A; git commit -qm o
  printf 'A note not committed yet.\n' >>"dev/TODO/$OTHER-thing.md"
  run --separate-stderr bash "$CP" "$ID" --keep "$OTHER"
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept:$OTHER"* ]]
  grep -qxF 'A note not committed yet.' "dev/TODO/$OTHER-thing.md"
  grep -q "^claimed_by: $me" "dev/TODO/$OTHER-thing.md"
  run git show --stat --format= HEAD
  [[ "$output" != *"$OTHER"* ]]
}
