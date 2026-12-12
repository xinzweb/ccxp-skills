#!/usr/bin/env bats
# Spike T20261207-299714: prototype SessionStart hook for repo freshness and the alerts due test. Temp dirs only.

load test_helper

setup() {
  export CCXP_ALERTS_DIR="$BATS_TEST_TMPDIR/alerts" CCXP_ALERTS_NOW=2000000000 HOME="$BATS_TEST_TMPDIR/h"
  mkdir -p "$HOME"
  git init -q --bare "$BATS_TEST_TMPDIR/origin.git"
  git clone -q "$BATS_TEST_TMPDIR/origin.git" "$BATS_TEST_TMPDIR/clone" 2>/dev/null
  git -C "$BATS_TEST_TMPDIR/clone" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
  git -C "$BATS_TEST_TMPDIR/clone" push -q origin HEAD 2>/dev/null
  HOOK="$REPO_ROOT/hooks/session-brief-hook.sh"
}

@test "fixture input: fetch happens, alerts due, output is valid SessionStart additionalContext" {
  git clone -q "$BATS_TEST_TMPDIR/origin.git" "$BATS_TEST_TMPDIR/other" 2>/dev/null
  git -C "$BATS_TEST_TMPDIR/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
  git -C "$BATS_TEST_TMPDIR/other" push -q origin HEAD 2>/dev/null
  run bash -c "echo '{\"hook_event_name\":\"SessionStart\",\"source\":\"startup\",\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK'"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$output")" = SessionStart ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Repo freshness: origin of'
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Slack alerts check: due now'
  # the fetch moved the remote-tracking ref to the other clone's commit; the working tree stayed on commit one
  [ "$(git -C "$BATS_TEST_TMPDIR/clone" rev-parse origin/HEAD 2>/dev/null || git -C "$BATS_TEST_TMPDIR/clone" rev-parse origin/master)" = "$(git -C "$BATS_TEST_TMPDIR/other" rev-parse HEAD)" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/clone" rev-list --count HEAD)" -eq 1 ]
}

@test "second run within the rate-limit gap omits the alerts line" {
  echo "{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}" | bash "$HOOK" >/dev/null
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK'"
  [ "$status" -eq 0 ]
  ! jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Slack alerts'
}

@test "failed fetch reports stale refs instead of failing" {
  git -C "$BATS_TEST_TMPDIR/clone" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK'"
  [ "$status" -eq 0 ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'fetch of .* failed'
}

@test "no git repo and alerts not due: silent" {
  mkdir -p "$CCXP_ALERTS_DIR"; echo 2000000000 > "$CCXP_ALERTS_DIR/last-check"
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/h\"}' | bash '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
