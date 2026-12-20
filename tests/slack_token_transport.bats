#!/usr/bin/env bats
# T20261001-319589: the SKILL files that still named a Slack MCP tool as the only
# transport must also name the bot-token form (`_slack/webapi.sh`) for headless ticks.

load test_helper

@test "drive escalation send names the token form and feeds its ts to threads.sh" {
  run grep -n 'webapi.sh post "\$DRIVE_ESCALATION_CHANNEL_ID"' "$REPO_ROOT/drive/SKILL.md"
  [ "$status" -eq 0 ]
  grep -q "jq -er 'select(.ok) | .ts'" "$REPO_ROOT/drive/SKILL.md"
  grep -q 'set -o pipefail; bash <skills-root>/_slack/webapi.sh post' "$REPO_ROOT/drive/SKILL.md"
}

@test "drive escalation text no longer says MCP is the only way" {
  run grep -n 'use the MCP `slack_send_message` tool (not the `/slack send` webhook) so that' "$REPO_ROOT/drive/SKILL.md"
  [ "$status" -ne 0 ]
}

@test "ccxp Phase 0.5 reclaim and claim-gap summaries name the token form" {
  sed -n '/#### Phase 0.5/,/^### Phase 1\|^## Phase 1/p' "$REPO_ROOT/ccxp/SKILL.md" > "$BATS_TEST_TMPDIR/p05.txt"
  grep -q 'reclaimed line to the standup channel (MCP `slack_send_message`; in a cron tick `bash <skills-root>/_slack/webapi.sh post' "$BATS_TEST_TMPDIR/p05.txt"
  grep -q 'Slack the summary to the standup channel (MCP `slack_send_message`, or in cron `bash <skills-root>/_slack/webapi.sh post' "$BATS_TEST_TMPDIR/p05.txt"
  [ "$(grep -c 'no Slack access` and go on' "$BATS_TEST_TMPDIR/p05.txt")" -eq 2 ]
}

@test "ccxp inherited escalation line and 1.4 scope note name the token form" {
  grep -q 'Inherited from `/drive`.*webapi.sh' "$REPO_ROOT/ccxp/SKILL.md"
  grep -q "Phase 0.5's two posts take the bot-token form" "$REPO_ROOT/ccxp/SKILL.md"
  ! grep -q 'Extending the same pattern to those sites is a reasonable follow-up, not done here' "$REPO_ROOT/ccxp/SKILL.md"
}

@test "secrets-management documents SLACK_BOT_TOKEN scope, rotation and channels" {
  f="$REPO_ROOT/secrets-management.md"
  grep -q 'SLACK_BOT_TOKEN' "$f"
  grep -q 'chat:write' "$f"
  grep -q 'channels:history' "$f"
  grep -qi 'invite' "$f"
}

@test "README no longer says labrun-rca and slack-check-reply still call MCP only" {
  ! grep -q 'rewrite pending as a follow-up' "$REPO_ROOT/README.md"
}

@test "rca step 5.5 post names the token form when no Slack MCP is present" {
  sed -n '/^### 5.5 Post to Slack/,/^### 6\./p' "$REPO_ROOT/rca/SKILL.md" > "$BATS_TEST_TMPDIR/rca55.txt"
  grep -q 'slack_send_message' "$BATS_TEST_TMPDIR/rca55.txt"
  grep -q "webapi.sh post" "$BATS_TEST_TMPDIR/rca55.txt"
  grep -q "SLACK_BOT_TOKEN" "$BATS_TEST_TMPDIR/rca55.txt"
}
