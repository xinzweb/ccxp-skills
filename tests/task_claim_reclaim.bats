#!/usr/bin/env bats
# `reclaimable` and plain `acquire` give one judgment (T20261230-324379). The gh, git-log, live-run and
# host probes are overridden functions, so no test reads GitHub or this repo's history.

load test_helper

HOLDER=cc1-22222222:bbbbbbbbbbbbbbbb
ME=cc1-11111111:aaaaaaaaaaaaaaaa

setup() {
  isolate_claimant_state
  unset TASK_CLAIM_STALE_HOURS TASK_CLAIM_STALE_DAYS TASK_CLAIM_DEAD_HOURS TASK_CLAIM_ALIVE_HOURS
  source "$REPO_ROOT/_session/task_claim.sh"
  export TASK_CLAIM_DIR="$BATS_TEST_TMPDIR/dev/TODO"; mkdir -p "$TASK_CLAIM_DIR"
  F="$TASK_CLAIM_DIR/T20000101-000001-demo.md"
  ID=T20000101-000001
  _tc_claimant_id() { printf '%s' "$ME"; }
  _tc_host_state() { printf 'unknown'; }
  _tc_has_live_run() { printf ''; }
  _tc_pr_activity_hours() { printf '99999'; }
  _tc_hours_since_last_commit() { printf '99999'; }
}

# claim <holder> [status]
claim() { printf -- '---\nstatus: %s\nclaimed_by: %s\n---\n\n# T\n' "${2:-In Progress}" "$1" > "$F"; }
field() { _tc_fm_get "$F" "$1"; }

# refused: exit 3, "claimed:<holder>", the file byte for byte as it was
refused() { # <holder>
  cp "$F" "$BATS_TEST_TMPDIR/before"
  run --separate-stderr _tc_acquire "$ID"
  [ "$status" -eq 3 ] || { echo "status $status: $output"; return 1; }
  [ "$output" = "claimed:$1" ] || { echo "got $output"; return 1; }
  cmp -s "$F" "$BATS_TEST_TMPDIR/before"
}

@test "reclaimable says reclaimable, so plain acquire takes the claim and records from whom" {
  claim "$HOLDER"
  [ "$(_tc_reclaimable "$ID")" = reclaimable ]
  run --separate-stderr _tc_acquire "$ID"
  [ "$status" -eq 0 ]
  [ "$output" = "taken-over:$HOLDER" ]
  [ "$(field claimed_by)" = "$ME" ]
  [ "$(field claimed_takeover_from)" = "$HOLDER" ]
  [ "$(field status)" = "In Progress" ]
  [[ "$stderr" != *FORCED* ]]
}

@test "reclaimable says live, so plain acquire is refused and writes nothing" {
  claim "$HOLDER"
  _tc_hours_since_last_commit() { printf '0'; }
  [ "$(_tc_reclaimable "$ID")" = live ]
  refused "$HOLDER"
}

@test "a person's name as holder is never taken over, however stale" {
  local who
  for who in Alex "Alex Doe" alex@example.com; do
    claim "$who"
    _tc_host_state() { printf 'gone'; }
    [ "$(_tc_reclaimable "$ID")" = live ]
    refused "$who"
  done
}

@test "a stale claim in a status reclaimable calls live is refused" {
  claim "$HOLDER" Design
  [ "$(_tc_reclaimable "$ID")" = live ]
  refused "$HOLDER"
}

@test "a judgment that cannot be made is not a yes" {
  claim "$HOLDER"
  _tc_reclaimable() { echo reclaimable; return 1; }
  refused "$HOLDER"
  _tc_reclaimable() { return 0; }
  refused "$HOLDER"
}

# Another session is inside its write (holds the file's lock) while we have already read the old holder: we
# wait, see a different holder, and refuse, even though the probes still say stale.
@test "the holder is read again inside the write: a claim that changed meanwhile is refused" {
  claim "$HOLDER"
  lock="$(_tc_claim_lock_path "$F")"
  lock_try "$lock"
  _tc_claimant_id() { : > "$BATS_TEST_TMPDIR/read-done"; printf '%s' "$ME"; }
  ( rc=0; _tc_acquire "$ID" > "$BATS_TEST_TMPDIR/b.out" 2>/dev/null || rc=$?; echo "$rc" > "$BATS_TEST_TMPDIR/b.rc" ) 3>&- &
  until [ -e "$BATS_TEST_TMPDIR/read-done" ]; do sleep 0.05; done
  claim cc1-33333333:cccccccccccccccc     # the other session's write
  lock_release "$lock"
  wait
  [ "$(cat "$BATS_TEST_TMPDIR/b.rc")" = 3 ]
  [ "$(cat "$BATS_TEST_TMPDIR/b.out")" = "claimed:cc1-33333333:cccccccccccccccc" ]
  [ "$(field claimed_by)" = cc1-33333333:cccccccccccccccc ]
}

@test "two sessions trying at the same time: exactly one takes a reclaimable claim" {
  claim "$HOLDER"
  # as in life: only the stale holder is quiet, whoever just took the claim is not
  _tc_hours_since_last_commit() { if [ "$(_tc_fm_get "$F" claimed_by)" = "$HOLDER" ]; then printf '99999'; else printf '0'; fi; }
  local n
  for n in 1 2; do
    ( _tc_claimant_id() { printf 'cc1-4444444%s:dddddddddddddddd' "$n"; }
      rc=0; _tc_acquire "$ID" > "$BATS_TEST_TMPDIR/$n.out" 2>/dev/null || rc=$?; echo "$rc" > "$BATS_TEST_TMPDIR/$n.rc" ) 3>&- &
  done
  wait
  [ "$(cat "$BATS_TEST_TMPDIR/1.rc" "$BATS_TEST_TMPDIR/2.rc" | sort | paste -sd' ' -)" = "0 3" ]
  winner="$(field claimed_by)"
  [[ "$winner" == cc1-4444444[12]:* ]]
  grep -qx "claimed:$winner" "$BATS_TEST_TMPDIR/1.out" "$BATS_TEST_TMPDIR/2.out"
}

@test "two clones taking the same reclaimable claim collide at merge, like any claim" {
  repo="$BATS_TEST_TMPDIR/repo"; mkdir -p "$repo/dev/TODO"; cd "$repo"
  git init -q -b main; git_identity "$repo"
  export TASK_CLAIM_DIR="$repo/dev/TODO"; F="$TASK_CLAIM_DIR/$ID-demo.md"
  claim "$HOLDER"; git add -A; git commit -qm base
  local n
  for n in 1 2; do
    git checkout -q -b "s$n" main
    _tc_claimant_id() { printf 'cc1-5555555%s:eeeeeeeeeeeeeeee' "$n"; }
    run --separate-stderr _tc_acquire "$ID"
    [ "$output" = "taken-over:$HOLDER" ]
    git commit -qam "claim $n"
  done
  git checkout -q main; git merge -q --no-edit s1
  run git merge --no-edit s2
  [ "$status" -ne 0 ]
  grep -q '^<<<<<<<' "$F"
}

@test "a task file in another repo than this directory is never judged stale from here" {
  local hub="$BATS_TEST_TMPDIR/hub" here="$BATS_TEST_TMPDIR/here"
  mkdir -p "$hub/dev/TODO" "$here"; git init -q "$hub"; git init -q "$here"; cd "$here"
  export TASK_CLAIM_DIR="$hub/dev/TODO"; F="$TASK_CLAIM_DIR/$ID-demo.md"
  claim "$HOLDER"
  refused "$HOLDER"
  cd "$hub"
  run --separate-stderr _tc_acquire "$ID"
  [ "$output" = "taken-over:$HOLDER" ]
}

@test "the lock is released after every outcome" {
  claim "$HOLDER"
  _tc_hours_since_last_commit() { printf '0'; }
  refused "$HOLDER"
  [ ! -e "$(_tc_claim_lock_path "$F")" ]
  claim ""
  _tc_acquire "$ID" >/dev/null 2>&1
  [ ! -e "$(_tc_claim_lock_path "$F")" ]
}
