#!/usr/bin/env bats
# Spike T20261207-304946: authz list -> native permission rules (prototype), plus the reclaim-sweep
# check for a dead session. Temp dirs and a hand-made sample list only; no real settings or authz file.
load test_helper

setup() {
  export CCXP_AUTHZ_FILE="$BATS_TEST_TMPDIR/ccxp-authz.json"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ccxp-ledger.json"
  cat > "$CCXP_AUTHZ_FILE" <<'J'
{"entries":{"tagging":{"value":"no"},"customer_visible_posts":{"value":"yes","quote":"sample owner words","date":"2026-01-01"}}}
J
  chmod 600 "$CCXP_AUTHZ_FILE"
  RULES="$REPO_ROOT/hud/scripts/authz-rules.sh"
  LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
}

@test "no key becomes ask, never allow" {
  run bash -c "bash '$LEDGER' authz show | bash '$RULES'"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.permissions.ask | index("Bash(git tag *)")'
  echo "$output" | jq -e '.permissions.ask | index("Bash(docker push *)")'
  echo "$output" | jq -e '.permissions | has("allow") | not'
}

@test "yes key emits no rule for that capability" {
  run bash -c "bash '$LEDGER' authz show | bash '$RULES'"
  echo "$output" | jq -e '.permissions.ask | index("Bash(gh issue comment *)") | not'
  echo "$output" | jq -e '.permissions.ask | index("mcp__claude_ai_Slack__slack_schedule_message") | not'
}

@test "admin_or_bypass is always a hard deny, even when the list says yes" {
  jq '.entries.admin_or_bypass={value:"yes"}' "$CCXP_AUTHZ_FILE" > "$BATS_TEST_TMPDIR/a" && mv "$BATS_TEST_TMPDIR/a" "$CCXP_AUTHZ_FILE"
  run bash -c "bash '$LEDGER' authz show | bash '$RULES'"
  echo "$output" | jq -e '.permissions.deny | index("Bash(gh pr merge *--admin*)")'
}

@test "reclaim: a dead owner with recent commit or PR activity is still live (no registry or lease check)" {
  source "$REPO_ROOT/_session/task_claim.sh"
  dead='cc1-deadbeef:0123456789abcdef'
  # owner session gone, but the last commit was 0 days ago: the sweep keeps the claim until the staleness window passes
  [ "$(_tc_reclaim_decide 'In Progress' "$dead" 0 99999 2 '')" = live ]
  [ "$(_tc_reclaim_decide 'In Progress' "$dead" 3 3 2 '')" = reclaimable ]
  [ "$(_tc_reclaim_decide 'In Progress' "$dead" 99999 99999 2 1)" = live ]
}
