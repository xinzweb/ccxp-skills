#!/usr/bin/env bats
# T20261211-203779 (spike T20261207-299714): SessionStart hook for repo freshness and the alerts due peek. Temp dirs only.

load test_helper

setup() {
  export CCXP_ALERTS_DIR="$BATS_TEST_TMPDIR/alerts" CCXP_ALERTS_NOW=2000000000 HOME="$BATS_TEST_TMPDIR/h"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-sessions"
  unset CCXP_ALERTS CCXP_NO_ACTIVE DRIVE_NO_ACTIVE
  export CCXP_AUTO_SYNC=0   # autosync is on by default; its tests live in repo_sync.bats
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  echo '{"agent":"ccxp-agent"}' > "$CLAUDE_CONFIG_DIR/settings.json"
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
  run bash -c "echo '{\"hook_event_name\":\"SessionStart\",\"source\":\"startup\",\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' all"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$output")" = SessionStart ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Repo freshness: origin of'
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Slack alerts check: a read is due'
  # the fetch moved the remote-tracking ref to the other clone's commit; the working tree stayed on commit one
  [ "$(git -C "$BATS_TEST_TMPDIR/clone" rev-parse origin/HEAD 2>/dev/null || git -C "$BATS_TEST_TMPDIR/clone" rev-parse origin/master)" = "$(git -C "$BATS_TEST_TMPDIR/other" rev-parse HEAD)" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/clone" rev-list --count HEAD)" -eq 1 ]
}

@test "alerts line is a peek: running the hook twice repeats it and leaves the window unconsumed" {
  echo "{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}" | bash "$HOOK" alerts >/dev/null
  [ ! -e "$CCXP_ALERTS_DIR/last-check" ]
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' alerts"
  [ "$status" -eq 0 ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Slack alerts check: a read is due'
  run bash "$REPO_ROOT/agent-pairing/scripts/alerts-due.sh" check
  [ "$status" -eq 0 ]
}

@test "alerts mode: no line without the persona (settings.json has no ccxp-agent)" {
  echo '{}' > "$CLAUDE_CONFIG_DIR/settings.json"
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' alerts"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "alerts mode never fetches and freshness mode never mentions alerts" {
  git clone -q "$BATS_TEST_TMPDIR/origin.git" "$BATS_TEST_TMPDIR/other" 2>/dev/null
  git -C "$BATS_TEST_TMPDIR/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
  git -C "$BATS_TEST_TMPDIR/other" push -q origin HEAD 2>/dev/null
  before=$(git -C "$BATS_TEST_TMPDIR/clone" for-each-ref refs/remotes)
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' alerts"
  [ "$(git -C "$BATS_TEST_TMPDIR/clone" for-each-ref refs/remotes)" = "$before" ]
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' freshness"
  [ "$status" -eq 0 ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Repo freshness'
  ! jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'Slack alerts'
}

@test "fetch works with neither timeout nor gtimeout and /bin/bash 3.2 semantics (empty array under set -u)" {
  mkdir -p "$BATS_TEST_TMPDIR/nobin"
  for t in git jq bash cat dirname env date; do ln -sf "$(command -v $t)" "$BATS_TEST_TMPDIR/nobin/$t"; done
  run env PATH="$BATS_TEST_TMPDIR/nobin" bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$HOOK' freshness"
  [ "$status" -eq 0 ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q 'was fetched at session start'
}

@test "active repo: a second repo named by active.sh resolve is fetched too" {
  git clone -q "$BATS_TEST_TMPDIR/origin.git" "$BATS_TEST_TMPDIR/act" 2>/dev/null
  mkdir -p "$BATS_TEST_TMPDIR/act/dev/TODO"
  fakeplug="$BATS_TEST_TMPDIR/plug"; mkdir -p "$fakeplug/hooks" "$fakeplug/_repos"
  cp "$HOOK" "$fakeplug/hooks/"
  printf '#!/usr/bin/env bash\n[ "$1" = resolve ] && echo "%s"\n' "$BATS_TEST_TMPDIR/act" > "$fakeplug/_repos/active.sh"
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/clone\"}' | bash '$fakeplug/hooks/session-brief-hook.sh' freshness"
  [ "$status" -eq 0 ]
  jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -q "origin of $BATS_TEST_TMPDIR/act was fetched"
}

@test "hooks.json wires its modes on startup|resume with the alerts hook short, and freshness long (the autosync step runs inside it)" {
  run jq -r '[.hooks.SessionStart[] | select(.matcher=="startup|resume") | .hooks[] | select(.command|test("session-brief-hook.sh"))] | map("\(.command|capture("hook.sh\"? ?(?<m>[a-z]+)").m) \(.timeout)") | join(",")' "$REPO_ROOT/hooks/hooks.json"
  [ "$output" = "alerts 5,freshness 20" ]
}

@test "persona shrank: ccxp-agent.md is at most 38738 bytes and keeps the consent anchors" {
  [ "$(wc -c < "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md")" -le 38738 ]
  grep -q 'Owner decision d115' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  grep -q 'you never run pull. Never check out' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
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
