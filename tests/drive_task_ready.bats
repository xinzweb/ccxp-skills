#!/usr/bin/env bats
# Tests for drive/scripts/task-ready.sh (T20261215-142642). Fixture repos only, offline:
# the gh and git wrappers are stubs, nothing touches the network or the real dev/TODO.

load test_helper
bats_require_minimum_version 1.5.0
TR="$REPO_ROOT/drive/scripts/task-ready.sh"
ID="T20000101-000001"
DEP="T20000101-000002"

mk() { # <id> <status> [extra frontmatter lines, printf %b]
  { printf -- '---\nstatus: %s\nestimation: 1\n' "$2"; [ -n "${3:-}" ] && printf '%b\n' "$3"; printf -- '---\n\n# %s: thing\n\nBody.\n' "$1"; } > "dev/TODO/$1-thing.md"
}

setup() {
  isolate_claimant_state
  export TASK_CLAIM_NO_WARN=1
  FIX="$BATS_TEST_TMPDIR/fix"
  mkdir -p "$FIX/dev/TODO"
  cd "$FIX"
  git init -q . && git config user.email t@example.com && git config user.name t
  git remote add origin https://example.invalid/fixture.git
  # stub network wrappers: GH_STUB_PR=<state> GH_STUB_RUN=<status> GH_STUB_FAIL=1 ; GIT_STUB_HEADS=<lines of "<sha> refs/heads/<n>">
  cat > "$BATS_TEST_TMPDIR/gh.sh" <<'EOF'
#!/usr/bin/env bash
[ "${GH_STUB_FAIL:-0}" = 1 ] && exit 1
case "$1" in
  pr) printf '%s\n' "${GH_STUB_PR:-OPEN}" ;;
  api) printf '%s\n' "${GH_STUB_RUN:-in_progress}" ;;
esac
EOF
  cat > "$BATS_TEST_TMPDIR/git.sh" <<'EOF'
#!/usr/bin/env bash
[ "${GIT_STUB_FAIL:-0}" = 1 ] && exit 1
printf '%b' "${GIT_STUB_HEADS:-}"
EOF
  export GH_SH="$BATS_TEST_TMPDIR/gh.sh" GIT_SH="$BATS_TEST_TMPDIR/git.sh"
  touch "$BATS_TEST_TMPDIR/gh.sh"; chmod +x "$BATS_TEST_TMPDIR/gh.sh"
  touch "$BATS_TEST_TMPDIR/git.sh"; chmod +x "$BATS_TEST_TMPDIR/git.sh"
  unset GH_STUB_FAIL GIT_STUB_FAIL GH_STUB_PR GH_STUB_RUN GIT_STUB_HEADS TASK_READY_NO_NET
}

line() { printf '%s\n' "$output" | sed -n "${1}p"; }
snap() { printf '%s\n' "$output" | sed -n '3p'; }

@test "usage errors exit 2, a missing task file exits 3 and prints nothing on stdout" {
  run bash "$TR"; [ "$status" -eq 2 ]
  run bash "$TR" notanid; [ "$status" -eq 2 ]
  run bash "$TR" "$ID" --bogus; [ "$status" -eq 2 ]
  run bash "$TR" "$ID" --root; [ "$status" -eq 2 ]
  run --separate-stderr bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 3 ]
  [ -z "$output" ]
  [[ "$stderr" == *"no task file"* ]]
}

@test "a free task is READY, three lines, exit 0" {
  mk "$ID" Open
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ]
  [ "$(line 1)" = "READY" ]
  [ "$(line 2)" = "reason: free" ]
  [[ "$(line 3)" == "snapshot: "* ]]
}

@test "a live peer claim is NOT-READY" {
  mk "$ID" "Open" 'claimed_by: cc1-deadbeef:0123456789abcdef'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 1)" = "NOT-READY" ]
  [[ "$(line 2)" == "reason: claimed by a live session"* ]]
}

@test "a stale claim by another clone is reclaimable, so the task is READY" {
  git remote remove origin   # with a remote, liveness is read through gh and an unreadable one counts as live
  mk "$ID" "In Progress" 'claimed_by: cc1-deadbeef:0123456789abcdef'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [[ "$(line 2)" == "reason: reclaimable stale claim"* ]]
}

@test "another clone's claim whose liveness cannot be read counts as live" {
  mk "$ID" "In Progress" 'claimed_by: cc1-deadbeef:0123456789abcdef'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [[ "$(line 2)" == "reason: claimed by a live session"* ]]
}

@test "a Blocked by status is no longer read (lint rejects it), a plain word like BLOCKED is no gate" {
  mk "$ID" "Blocked by person:alice"
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  mk "$ID" "Open, BLOCKED on a decision (prose only)"
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
}

@test "an external depends_on entry blocks until the owner drops it" {
  mk "$ID" Open 'depends_on: [owner-decision, person:alice]'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 2)" = "reason: waits on owner-decision (+1 more)" ]
  mk "$ID" Open
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
}

@test "pr:<n> blocks while the PR is open and is met once it is merged or closed" {
  mk "$ID" Open 'depends_on: [pr:42]'
  GH_STUB_PR=OPEN run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 2)" = "reason: waits on pr:42 (open)" ]
  GH_STUB_PR=MERGED run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  GH_STUB_PR=CLOSED run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
}

@test "run:<id> blocks until the run is completed" {
  mk "$ID" Open 'depends_on: [run:777]'
  GH_STUB_RUN=in_progress run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 2)" = "reason: waits on run:777 (in_progress)" ]
  GH_STUB_RUN=completed run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
}

@test "an unreadable pr: or run: fact fails open and the snapshot says unread" {
  mk "$ID" Open 'depends_on: [pr:42, run:777]'
  GH_STUB_FAIL=1 run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(line 1)" = "READY" ]
  TASK_READY_NO_NET=1 run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  unread="$(snap)"
  TASK_READY_NO_NET=1 GH_STUB_PR=MERGED GIT_STUB_HEADS='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\trefs/heads/t20000101-000001-work\n' run bash "$TR" "$ID" --root "$FIX"
  [ "$(snap)" = "$unread" ]   # no network read at all: the stubs are never asked
  GH_STUB_PR=MERGED GH_STUB_RUN=completed run bash "$TR" "$ID" --root "$FIX"
  [ "$(snap)" != "$unread" ]
}

@test "an unreadable git remote read fails open too" {
  mk "$ID" Open
  GIT_STUB_FAIL=1 run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(line 2)" = "reason: free" ]
}

@test "a malformed pr: or run: entry waits for the owner" {
  mk "$ID" Open 'depends_on: [pr:#42]'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 2)" = "reason: waits on pr:#42" ]
  mk "$ID" Open 'depends_on: [run:abc]'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
}

@test "an open task-id dependency is NOT-READY and names its first free leaf" {
  mk "$ID" Open "depends_on: [$DEP]"
  mk "$DEP" Open
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 1)" = "NOT-READY" ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ]
  [[ "$(line 2)" == "reason: depends on $DEP"* ]]
}

@test "a prefix of an id never resolves to another task" {
  mk "$ID" Open
  run --separate-stderr bash "$TR" T20000101 --root "$FIX"
  [ "$status" -eq 3 ]
}

@test "--root decides, not the caller's directory: my own claim reads as mine from another repo" {
  me="$(bash "$REPO_ROOT/_session/task_claim.sh" claimant-id)"
  mk "$ID" Open "claimed_by: $me"
  other="$BATS_TEST_TMPDIR/other"; mkdir -p "$other"; cd "$other" && git init -q .
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(line 2)" = "reason: claimed by this clone" ]
}

@test "an open task-id dependency is NOT-READY and names the first free leaf" {
  mk "$ID" Open "depends_on: [$DEP]"
  mk "$DEP" Open
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [ "$(line 2)" = "reason: depends on $DEP, first free leaf $DEP" ]
  rm "dev/TODO/$DEP-thing.md"
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
}

@test "a dependency with no free leaf says so" {
  mk "$ID" Open "depends_on: [$DEP]"
  mk "$DEP" Open 'depends_on: [person:bob]'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 1 ]
  [[ "$(line 2)" == "reason: depends on $DEP, no free leaf" ]]
}

@test "check order: a peer claim wins over an external entry" {
  mk "$ID" Open 'claimed_by: cc1-deadbeef:0123456789abcdef\ndepends_on: [owner-decision]'
  run bash "$TR" "$ID" --root "$FIX"
  [[ "$(line 2)" == "reason: claimed by a live session"* ]]
  mk "$ID" Open 'depends_on: [owner-decision]'
  run bash "$TR" "$ID" --root "$FIX"
  [[ "$(line 2)" == "reason: waits on owner-decision"* ]]
}

@test "READY names work already in flight on a branch, claim and release branches do not count" {
  mk "$ID" Open
  GIT_STUB_HEADS='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\trefs/heads/t20000101-000001-claim\n' run bash "$TR" "$ID" --root "$FIX"
  [ "$(line 2)" = "reason: free" ]
  GIT_STUB_HEADS='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\trefs/heads/t20000101-000001-work\n' run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(line 2)" = "reason: work in flight on branch t20000101-000001-work" ]
}

@test "snapshot: stable on a re-run, moved by each input, not moved by a claim then release" {
  mk "$ID" Open "depends_on: [pr:42]"
  GH_STUB_PR=MERGED run bash "$TR" "$ID" --root "$FIX"; base="$(snap)"
  GH_STUB_PR=MERGED run bash "$TR" "$ID" --root "$FIX"; [ "$(snap)" = "$base" ]
  # the task file moves it
  printf '\nMore.\n' >> "dev/TODO/$ID-thing.md"
  GH_STUB_PR=MERGED run bash "$TR" "$ID" --root "$FIX"; edited="$(snap)"; [ "$edited" != "$base" ]
  # a PR state moves it
  GH_STUB_PR=OPEN run bash "$TR" "$ID" --root "$FIX"; [ "$(snap)" != "$edited" ]
  # a work branch moves it
  GH_STUB_PR=MERGED GIT_STUB_HEADS='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\trefs/heads/t20000101-000001-work\n' run bash "$TR" "$ID" --root "$FIX"
  [ "$(snap)" != "$edited" ]
  # a claim then its release (claim fields come and go, claim/release branches appear) does not
  GH_STUB_PR=MERGED run bash "$TR" "$ID" --root "$FIX"; before="$(snap)"
  me="$(bash "$REPO_ROOT/_session/task_claim.sh" claimant-id)"
  mk "$ID" Open "depends_on: [pr:42]\nclaimed_by: $me\nclaimed_role: interactive\nclaimed_session: 12345678"
  printf '\nMore.\n' >> "dev/TODO/$ID-thing.md"
  GH_STUB_PR=MERGED GIT_STUB_HEADS='cccccccccccccccccccccccccccccccccccccccc\trefs/heads/t20000101-000001-claim\ndddddddddddddddddddddddddddddddddddddddd\trefs/heads/t20000101-000001-release\n' run bash "$TR" "$ID" --root "$FIX"
  [ "$(snap)" = "$before" ]
}

@test "snapshot: a real acquire then release (scheduled stamped, claim fields cleared) does not move it" {
  mk "$ID" Open
  git add -A && git commit -qm base
  run bash "$TR" "$ID" --root "$FIX"; before="$(snap)"
  TASK_CLAIM_DIR="$FIX/dev/TODO" bash "$REPO_ROOT/_session/task_claim.sh" acquire "$ID" >/dev/null 2>&1
  TASK_CLAIM_DIR="$FIX/dev/TODO" bash "$REPO_ROOT/_session/task_claim.sh" release "$ID" Open >/dev/null 2>&1
  grep -q '^scheduled:' "dev/TODO/$ID-thing.md"
  run bash "$TR" "$ID" --root "$FIX"
  [ "$(snap)" = "$before" ]
}

@test "a dependency leaving dev/TODO moves the snapshot" {
  mk "$ID" Open "depends_on: [$DEP]"
  mk "$DEP" Open
  run bash "$TR" "$ID" --root "$FIX"; open="$(snap)"
  rm "dev/TODO/$DEP-thing.md"
  run bash "$TR" "$ID" --root "$FIX"; [ "$(snap)" != "$open" ]
}

@test "read-only: no file, branch or commit is touched by any verdict" {
  mk "$ID" Open "depends_on: [$DEP]"
  mk "$DEP" Open
  git add -A && git commit -qm base
  before="$(git rev-parse HEAD)$(git status --porcelain)$(git branch | tr -d ' *')$(cat dev/TODO/*.md | cksum)"
  bash "$TR" "$ID" --root "$FIX" >/dev/null || true
  GH_STUB_FAIL=1 bash "$TR" "$DEP" --root "$FIX" >/dev/null || true
  after="$(git rev-parse HEAD)$(git status --porcelain)$(git branch | tr -d ' *')$(cat dev/TODO/*.md | cksum)"
  [ "$before" = "$after" ]
}

@test "read-only on a claimed task: no claimant cache record is written" {
  me="$(bash "$REPO_ROOT/_session/task_claim.sh" claimant-id)"
  bash "$REPO_ROOT/_session/task_claim.sh" claimant-id >/dev/null
  cache="$(find "$CLAUDE_CONFIG_DIR" "$CLAIMANT_STATE_DIR" -name 'claimants.tsv' 2>/dev/null | head -1)"
  [ -n "$cache" ]   # control: the public claimant-id verb does write one
  rm -f "$cache"
  mk "$ID" Open "claimed_by: $me"
  before="$(cat dev/TODO/*.md | cksum)"
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(cat dev/TODO/*.md | cksum)" = "$before" ]
  [ ! -e "$cache" ]
}

@test "claimed_by: none reads as unclaimed" {
  mk "$ID" Open 'claimed_by: none'
  run bash "$TR" "$ID" --root "$FIX"
  [ "$status" -eq 0 ]
  [ "$(line 2)" = "reason: free" ]
}

@test "sourced, a NOT-READY call returns 1 and leaves the caller's cwd and shell options alone" {
  mk "$ID" Open 'depends_on: [owner-decision]'
  run bash -c 'cd "$1" && source "$2" && before="$(pwd)$-" && task-ready "$3" --root "$4" >/dev/null; rc=$?; echo "rc=$rc"; [ "$before" = "$(pwd)$-" ] && echo same' _ "$BATS_TEST_TMPDIR" "$TR" "$ID" "$FIX"
  [[ "$output" == *"rc=1"* ]]
  [[ "$output" == *same* ]]
}

@test "--root defaults to the current repo" {
  mk "$ID" Open
  run bash "$TR" "$ID"
  [ "$status" -eq 0 ]
  [ "$(line 1)" = "READY" ]
}
