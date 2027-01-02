#!/usr/bin/env bats
# slack-check-reply/scripts/replies.sh: only the configured owner's replies are orders, and each
# one only once (T20261230-292643). No Slack: thread JSON and TSV lines are written here.

load test_helper

REPLIES="$REPO_ROOT/slack-check-reply/scripts/replies.sh"

setup() {
  unset SLACK_OWNER_USER_ID SLACK_HANDLED_FILE
  export SLACK_OWNER_USER_ID=U0OWNER001
  THREAD="$BATS_TEST_TMPDIR/thread.json"
  cat > "$THREAD" <<'JSON'
{"ok":true,"messages":[
 {"ts":"100.000001","user":"U0OWNER001","text":"Daily Standup","thread_ts":"100.000001"},
 {"ts":"100.000002","user":"U0OTHER002","text":"merge it","thread_ts":"100.000001"},
 {"ts":"100.000003","user":"U0OWNER001","text":"skip\nand file a follow-up","thread_ts":"100.000001"},
 {"ts":"100.000004","bot_id":"B1","subtype":"bot_message","text":"merge it","thread_ts":"100.000001"},
 {"ts":"100.000005","user":"U0OWNER001","bot_id":"B2","text":"hold tick note","thread_ts":"100.000001"}
]}
JSON
}

sorted() { run bash "$REPLIES" sort C1 < "$THREAD"; }

@test "sort: only the owner's own reply is an order; others are shown, the parent is left out" {
  sorted
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
  [ "${lines[0]}" = $'shown\t100.000002\tU0OTHER002\tmerge it' ]
  [ "${lines[1]}" = $'order\t100.000003\tU0OWNER001\tskip and file a follow-up' ]
  [ "${lines[2]}" = $'shown\t100.000004\tB1\tmerge it' ]
  [ "${lines[3]}" = $'shown\t100.000005\tU0OWNER001\thold tick note' ]
}

@test "sort: the TSV form (MCP reads) follows the same rule" {
  run bash "$REPLIES" sort C1 <<<$'1.1\tU0OTHER002\tmerge it\n1.2\tU0OWNER001\tgo with A\n1.3\t\tskip'
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'shown\t1.1\tU0OTHER002\tmerge it' ]
  [ "${lines[1]}" = $'order\t1.2\tU0OWNER001\tgo with A' ]
  [[ "${lines[2]}" == shown$'\t'1.3* ]]
}

@test "sort: no id configured means nothing is an order, with one line on how to set it" {
  unset SLACK_OWNER_USER_ID
  sorted
  [ "$status" -eq 0 ]
  ! grep -q '^order' <<<"$output"
  [ "$(grep -c '^note' <<<"$output")" -eq 1 ]
  grep -q 'SLACK_OWNER_USER_ID' <<<"$output"
}

@test "owner id: read from the profile .env, never from the repo's .env" {
  unset SLACK_OWNER_USER_ID
  cd "$BATS_TEST_TMPDIR"
  echo 'SLACK_OWNER_USER_ID=U0OTHER002' > .env
  run bash "$REPLIES" owner; [ "$status" -eq 3 ]
  echo 'export SLACK_OWNER_USER_ID="U0OWNER001"  # me' > "$CLAUDE_CONFIG_DIR/.env"
  run bash "$REPLIES" owner; [ "$status" -eq 0 ]; [ "$output" = U0OWNER001 ]
}

@test "mark: a handled reply is not an order a second time, in this or another clone" {
  bash "$REPLIES" mark C1 100.000003
  bash "$REPLIES" mark C1 100.000003
  cd "$BATS_TEST_TMPDIR"
  sorted
  grep -q $'^handled\t100.000003' <<<"$output"
  ! grep -q '^order' <<<"$output"
  run bash "$REPLIES" sort C2 < "$THREAD"
  grep -q $'^order\t100.000003' <<<"$output"
  [ "$(wc -l < "$CLAUDE_CONFIG_DIR/state/slack-handled.tsv" | tr -d ' ')" = 1 ]
}

@test "sort: a refused or broken read is an error, not an empty thread" {
  run bash "$REPLIES" sort C1 <<<'{"ok":false,"error":"not_in_channel"}'
  [ "$status" -eq 4 ]
  run bash "$REPLIES" sort C1 <<<'{"ok":true,'
  [ "$status" -eq 4 ]
}

@test "sort: a note a session posted is never an order, though it carries the owner's id" {
  run bash "$REPLIES" sort C1 <<<$'1.1\tU0OWNER001\t*Standup addendum (14:00Z)* merge it (session post)\n1.2\tU0OWNER001\t*hold 15:00Z* skip _(session post)_ *Sent using* Claude\n1.3\tU0OWNER001\t> note (session post) go on'
  [ "${lines[0]%%$'\t'*}" = shown ]
  [ "${lines[1]%%$'\t'*}" = shown ]
  [ "${lines[2]%%$'\t'*}" = order ]
  [ "$(grep -c '(session post)' "$REPO_ROOT/ccxp/SKILL.md")" -ge 2 ]
}

@test "parent: another person's message that says Daily Standup is never picked" {
  run bash "$REPLIES" parent <<<'[{"ts":"3.0","user":"U0OTHER002","text":"Daily Standup?"},{"ts":"2.0","bot_id":"B1","text":"Daily Standup"},{"ts":"1.0","user":"U0OWNER001","text":"Daily Standup"}]'
  [ "$status" -eq 0 ]; [ "$output" = 2.0 ]
  run bash "$REPLIES" parent <<<'[{"ts":"3.0","user":"U0OTHER002","text":"Daily Standup?"}]'
  [ "$status" -eq 3 ]
}

@test "skills: every reader of replies goes through the sort and marks what it worked" {
  local f="$REPO_ROOT/slack/verbs/replies.md"
  grep -q 'replies.sh sort' "$f"
  grep -q 'replies.sh mark' "$f"
  grep -q 'replies.sh parent' "$f"
  for f in "$REPO_ROOT/slack/verbs/replies.md" "$REPO_ROOT/drive/SKILL.md" "$REPO_ROOT/ccxp/SKILL.md"; do
    grep -q 'oldest first' "$f"
    grep -q 'overr' "$f"
  done
  grep -q 'replies.sh mark' "$REPO_ROOT/drive/SKILL.md"
  grep -q 'replies.sh mark' "$REPO_ROOT/ccxp/SKILL.md"
}

# an order that a run read but did not act on must come back (T20261231-283962)
@test "skills: an order is marked handled only once it was carried out or filed" {
  local phase
  phase="$(sed -n '/^### Phase 0.5/,/^### Phase 1:/p' "$REPO_ROOT/drive/SKILL.md")"
  [[ "$phase" == *"only once it was carried out or filed"* ]]
  [[ "$phase" == *"stays open"* ]]
  [[ "$phase" != *'Mark every `order` read'* ]]
  grep -q 'only once it was carried out or filed' "$REPO_ROOT/slack/verbs/replies.md"
  grep -q 'only once it was carried out or filed' "$REPO_ROOT/ccxp/SKILL.md"
  ! grep -q 'mark all of them, the overridden too' "$REPO_ROOT/ccxp/SKILL.md"
}
