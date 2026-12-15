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

# T20261212-318412: `ledger.sh authz rules` (print-only generator). Seams: the verb's stdout/stderr/exit
# and the generator's stdin contract. Settings files and the authz file are never written.

@test "authz rules: no key is ask, yes key is nothing, admin_or_bypass is deny, never allow" {
  run bash -c "bash '$LEDGER' authz rules 2>/dev/null"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.permissions.ask | index("Bash(git tag *)")'
  echo "$output" | jq -e '.permissions.ask | index("Bash(gh issue comment *)") | not'
  echo "$output" | jq -e '.permissions.deny | index("Bash(gh pr merge *--admin*)")'
  echo "$output" | jq -e '.permissions | keys == ["ask","deny"]'
}

@test "authz rules: with no authz file every mapped capability is ask (unlisted reads as no)" {
  rm -f "$CCXP_AUTHZ_FILE"
  run bash -c "bash '$LEDGER' authz rules 2>/dev/null"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.permissions.ask | index("Bash(gh issue comment *)")'
  echo "$output" | jq -e '.permissions.ask | index("mcp__claude_ai_Gmail__send_message")'
  echo "$output" | jq -e '.permissions | has("allow") | not'
  [ ! -e "$CCXP_AUTHZ_FILE" ]
}

@test "authz rules: stdout is only the JSON fragment, the note goes to stderr, nothing is written" {
  mkdir -p "$BATS_TEST_TMPDIR/proj/.claude"
  echo '{"sentinel":true}' > "$BATS_TEST_TMPDIR/proj/.claude/settings.json"
  before=$(cksum < "$CCXP_AUTHZ_FILE"); sbefore=$(cksum < "$BATS_TEST_TMPDIR/proj/.claude/settings.json")
  cd "$BATS_TEST_TMPDIR/proj"
  bash "$LEDGER" authz rules >"$BATS_TEST_TMPDIR/out" 2>"$BATS_TEST_TMPDIR/err"
  jq -e . "$BATS_TEST_TMPDIR/out" >/dev/null
  grep -qi 'not applied' "$BATS_TEST_TMPDIR/err"
  grep -qi 'not verified' "$BATS_TEST_TMPDIR/err"
  [ "$before" = "$(cksum < "$CCXP_AUTHZ_FILE")" ]
  [ "$sbefore" = "$(cksum < "$BATS_TEST_TMPDIR/proj/.claude/settings.json")" ]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/proj/.claude" | grep -v '^settings.json$')" ]
}

@test "authz rules: a key with a yes elsewhere still asks for the shared MCP tool while another key is no" {
  # slack_send_message maps to customer_visible_posts and third_party_messages; one yes must not silence the other no
  run bash -c "bash '$LEDGER' authz rules 2>/dev/null"
  echo "$output" | jq -e '.permissions.ask | index("mcp__claude_ai_Slack__slack_send_message")'
}

@test "authz rules: unknown subcommand usage lists rules" {
  run bash "$LEDGER" authz bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *rules* ]]
}

@test "generator: empty, non-JSON and non-array input exit 2 with a message" {
  for in in '' 'not json' '{"a":1}' '"str"' '[1,2]'; do
    run bash -c "printf '%s' '$in' | bash '$RULES'"
    [ "$status" -eq 2 ]
    [[ "$output" == *authz-rules* ]]
  done
}

@test "generator: an empty array is valid and yields the all-ask fragment" {
  run bash -c "echo '[]' | bash '$RULES'"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.permissions.ask | index("Bash(git tag *)")'
}

@test "docs: no native allow rule text in the consent or hud docs" {
  run grep -c '"allow"' "$REPO_ROOT/agent-pairing/consent.md" "$REPO_ROOT/hud/README.md"
  [[ "$output" != *:[1-9]* ]]
}

@test "docs: the fragment note records the two gaps as not verified" {
  grep -q 'authz rules' "$REPO_ROOT/hud/README.md"
  grep -q 'authz rules' "$REPO_ROOT/agent-pairing/consent.md"
  grep -qi 'not verified' "$REPO_ROOT/agent-pairing/consent.md"
  grep -qi 'not verified' "$REPO_ROOT/hud/README.md"
}
