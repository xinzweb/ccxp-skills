#!/usr/bin/env bats
# Tests for _session/claimant-cache.sh and the whois / claimants verbs
# (T20261012-342180). Everything runs under a temp CLAUDE_CONFIG_DIR.

load test_helper
setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  unset CLAIMANT_STATE_DIR CLAIMANT_CACHE_FILE
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/no-active-repo"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  export LOCK_STATE_DIR="$BATS_TEST_TMPDIR/clone-locks" LOCK_SELF_PID="$$"   # acquire takes the clone lock (T20261019-187676)
  TC="$REPO_ROOT/_session/task_claim.sh"
  CACHE="$CLAUDE_CONFIG_DIR/ccxp/claimants.tsv"
  CLONE="$BATS_TEST_TMPDIR/clone"
  mkdir -p "$CLONE"
  git -C "$CLONE" init -q -b feat-x
  git -C "$CLONE" remote add origin git@github.com:acme/widgets.git
  source "$REPO_ROOT/_session/claimant-id.sh"
  source "$REPO_ROOT/_session/lock.sh"
  source "$REPO_ROOT/_session/claimant-cache.sh"
  ID="$(claimant_id "$CLONE")"
}

@test "record writes a mode-600 cache under the profile dir" {
  claimant_cache_record "$ID" "$CLONE"
  [ -f "$CACHE" ]
  [ "$(stat -c %a "$CACHE" 2>/dev/null || stat -f %Lp "$CACHE")" = 600 ]
  grep -q "acme/widgets" "$CACHE"
  grep -q "feat-x" "$CACHE"
}

@test "record is idempotent: one row per id, last_seen refreshed" {
  claimant_cache_record "$ID" "$CLONE"
  claimant_cache_record "$ID" "$CLONE"
  [ "$(grep -c "^$ID" "$CACHE")" = 1 ]
  [ "$(wc -l < "$CACHE")" = 1 ]
}

@test "the cache never contains the claimant secret" {
  claimant_cache_record "$ID" "$CLONE"
  secret="$(claimant_secret)"
  [ -n "$secret" ]
  ! grep -q "$secret" "$CACHE"
}

@test "concurrent writers keep every row and a valid file" {
  local i
  for i in 1 2 3 4 5 6 7 8; do
    mkdir -p "$BATS_TEST_TMPDIR/c$i"
    claimant_cache_record "$(claimant_id "$BATS_TEST_TMPDIR/c$i")" "$BATS_TEST_TMPDIR/c$i" &
  done
  wait
  [ "$(wc -l < "$CACHE")" = 8 ]
  [ "$(awk -F'\t' 'NF==5' "$CACHE" | wc -l)" = 8 ]
}

@test "whois hit, with owned: prefix too" {
  claimant_cache_record "$ID" "$CLONE"
  run claimant_cache_whois "$ID"
  [ "$status" = 0 ]
  [[ "$output" == *"clone_path=$CLONE"* ]]
  [[ "$output" == *"repo=acme/widgets"* ]]
  [[ "$output" == *"branch=feat-x"* ]]
  [[ "$output" == *"path=ok"* ]]
  run claimant_cache_whois "owned:$ID"
  [ "$status" = 0 ]
}

@test "whois miss on this machine" {
  run claimant_cache_whois "cc1-$(claimant_machine_id):0000000000000000"
  [ "$status" = 1 ]
  [[ "$output" == *"not in cache"* ]]
}

@test "whois foreign host reports other host, not a failure of the lookup" {
  run claimant_cache_whois "cc1-deadbeef:0123456789abcdef"
  [ "$status" = 2 ]
  [[ "$output" == *"other host"* ]]
}

@test "whois flags a missing path and derives hub_task from a target clone" {
  local t="$BATS_TEST_TMPDIR/T20261012-342180-foo-target"
  mkdir -p "$t"
  local tid; tid="$(claimant_id "$t")"
  claimant_cache_record "$tid" "$t"
  run claimant_cache_whois "$tid"
  [[ "$output" == *"hub_task=T20261012-342180"* ]]
  rmdir "$t"
  run claimant_cache_whois "$tid"
  [[ "$output" == *"path=missing"* ]]
}

@test "claimants --prune removes only entries whose path is gone" {
  claimant_cache_record "$ID" "$CLONE"
  mkdir -p "$BATS_TEST_TMPDIR/gone"
  local gid; gid="$(claimant_id "$BATS_TEST_TMPDIR/gone")"
  claimant_cache_record "$gid" "$BATS_TEST_TMPDIR/gone"
  rmdir "$BATS_TEST_TMPDIR/gone"
  run claimant_cache_list
  [[ "$output" == *"path=missing"* ]]
  run claimant_cache_prune
  [ "$output" = 1 ]
  [ "$(wc -l < "$CACHE")" = 1 ]
  grep -q "^$ID" "$CACHE"
  [ "$(stat -c %a "$CACHE" 2>/dev/null || stat -f %Lp "$CACHE")" = 600 ]
}

@test "CLAUDE_CONFIG_DIR override decides the cache location" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/other"
  run bash -c "source '$REPO_ROOT/_session/claimant-id.sh'; source '$REPO_ROOT/_session/lock.sh'; source '$REPO_ROOT/_session/claimant-cache.sh'; claimant_cache_file"
  [ "$output" = "$BATS_TEST_TMPDIR/other/ccxp/claimants.tsv" ]
}

@test "an overridden CLAIMANT_STATE_DIR keeps the cache out of the real profile" {
  export CLAIMANT_STATE_DIR="$BATS_TEST_TMPDIR/sandbox-state"
  [ "$(claimant_cache_file)" = "$BATS_TEST_TMPDIR/sandbox-state/claimants.tsv" ]
}

@test "task_claim.sh claimant-id records, whois and claimants resolve it" {
  cd "$CLONE"
  id="$(bash "$TC" claimant-id)"
  run bash "$TC" whois "owned:$id"
  [ "$status" = 0 ]
  [[ "$output" == *"repo=acme/widgets"* ]]
  run bash "$TC" claimants
  [[ "$output" == "$id "* ]]
  run bash "$TC" claimants --prune
  [ "$output" = 0 ]
}

@test "acquire records the claimant, and a cache failure never fails the claim" {
  cd "$CLONE"
  mkdir -p dev/TODO
  printf -- '---\nstatus: Open\nestimation: 1\nsource: x\n---\n\n# T20261212-111111: t\n' > dev/TODO/T20261212-111111-t.md
  run bash "$TC" acquire T20261212-111111
  [ "$status" = 0 ]
  [ -f "$CACHE" ]
  rm -rf "$CLAUDE_CONFIG_DIR/ccxp"; : > "$CLAUDE_CONFIG_DIR/ccxp"   # a file where the dir should be
  printf -- '---\nstatus: Open\nestimation: 1\nsource: x\n---\n\n# T20261212-222222: t\n' > dev/TODO/T20261212-222222-t.md
  run bash "$TC" acquire T20261212-222222
  [ "$status" = 0 ]
}

@test "a clone with no origin and no branch round-trips through whois, list and prune" {
  local bare="$BATS_TEST_TMPDIR/bare"
  mkdir -p "$bare"
  git -C "$bare" init -q
  git -C "$bare" checkout -q --detach 2>/dev/null || true
  local bid; bid="$(claimant_id "$bare")"
  claimant_cache_record "$bid" "$bare"
  [ "$(awk -F'\t' 'NF==5' "$CACHE" | wc -l)" = 1 ]
  run claimant_cache_whois "$bid"
  [[ "$output" == *"repo=- "* ]]
  [[ "$output" == *"last_seen=20"* ]]
  run claimant_cache_prune
  [ "$output" = 0 ]
  [ "$(awk -F'\t' 'NF==5' "$CACHE" | wc -l)" = 1 ]
}
