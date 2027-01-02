#!/usr/bin/env bats
# One bad value or one bad line costs only itself (T20261231-283962): the ledger, the decisions log, the authorization
# list and the lessons file. Scratch dirs only.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_LEDGER_FILE="$CLAUDE_CONFIG_DIR/ccxp-ledger.json"
  unset CCXP_SESSION CCXP_SESSIONS_DIR CCXP_DECISIONS_FILE CCXP_AUTHZ_FILE CCXP_LESSONS_FILE CCXP_THREAD
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"; LESSONS="$REPO_ROOT/hud/scripts/lessons.sh"
  F="$CCXP_LEDGER_FILE"
}

L() { bash "$LEDGER" "$@"; }

# a healthy ledger, written by the script itself
seed() {
  L next add "old next" >/dev/null
  L start 7 "old job" --no-task test >/dev/null
  L next add "second" >/dev/null
}

edit() { jq "$1" "$F" > "$F.edit" && mv "$F.edit" "$F"; }

@test "a wrong-typed field leaves the good rows readable, and a write keeps them and the value" {
  seed
  edit '.threads = [{slug: "th", title: "a thread", links: {tasks: "T1"}}]'
  run --separate-stderr L show
  [[ "$output" == *"old next"* && "$output" == *"old job"* ]]
  L next add "new next" >/dev/null
  [ "$(jq -r '[.next[].text] | join(",")' "$F")" = "old next,second,new next" ]
  [ "$(jq -r '.running[0].title' "$F")" = "old job" ]
  [ "$(jq -r '.threads[0].links.tasks' "$F")" = T1 ]
}

@test "a write keeps the rows, fields and keys it does not understand" {
  seed
  edit '.next += [{ref: 5, text: "numeric ref"}, "a bare string"] | .parked += [17] | .running[0].title = 12
        | .next[0].extra = "x" | .custom = {mine: true} | .threads = "not a list"'
  run --separate-stderr L next add "new next"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"kept under \"unread\""* ]]
  [ "$(jq -c '[.unread.next[] | (.ref? // .)]' "$F" 2>/dev/null || true)" = '[5,"a bare string"]' ]
  [ "$(jq -c '.unread.parked' "$F")" = '[17]' ]
  [ "$(jq -c '.unread.threads' "$F")" = '["not a list"]' ]
  [ "$(jq -c '.custom' "$F")" = '{"mine":true}' ]
  [ "$(jq -r '.next[0].extra' "$F")" = x ]
  [ "$(jq -c '.running[0].title' "$F")" = 12 ]
  # a second write adds nothing twice, and a finished job goes
  L finish 7
  [ "$(jq -c '.unread.parked' "$F")" = '[17]' ]
  [ "$(jq '.unread.next | length' "$F")" = 2 ]
  [ "$(jq '.running | length' "$F")" = 0 ]
}

@test "a wrong-typed counter never hands out a ref that is in use" {
  seed
  edit '.ref_counters = "lost" | .lifetime_jobs = "lost"'
  run L next add "third"
  [ "${lines[${#lines[@]} - 1]}" = n3 ]
  [ "$(L job next)" = 8 ]
}

@test "a file that cannot be read is set aside with a message and never overwritten" {
  seed
  printf '{"schema":4,"next":[{"ref":"n1","text":"cut off' > "$F"
  cp "$F" "$BATS_TEST_TMPDIR/before"
  run --separate-stderr L show
  [[ "$stderr" == *"cannot be read"* ]]
  cmp "$F" "$BATS_TEST_TMPDIR/before"
  run --separate-stderr L next add "after"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"set aside as $F.unreadable-"* ]]
  cmp "$F".unreadable-* "$BATS_TEST_TMPDIR/before"
  [ "$(jq -r '.next[0].text' "$F")" = after ]
}

@test "a ledger that is not an object is set aside too" {
  echo '["rows"]' > "$F"
  run --separate-stderr L next add "after"
  [[ "$stderr" == *"set aside as"* ]]
  [ "$(cat "$F".unreadable-*)" = '["rows"]' ]
}

@test "decision: a write keeps the fields it does not know and the values it could not read" {
  L decision add "keep the logs" >/dev/null
  D="$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
  jq '.mine = 1 | .decisions[0].extra = "x" | .decisions[0].added_at = 20260101' "$D" > "$D.edit" && mv "$D.edit" "$D"
  L decision add "second" >/dev/null
  [ "$(jq -c '[.mine, .decisions[0].extra, .decisions[0].added_at, (.decisions | length)]' "$D")" = '[1,"x",20260101,2]' ]
}

@test "authz: set keeps other entries as they are and refuses a list of the wrong type" {
  A="$CLAUDE_CONFIG_DIR/ccxp-authz.json"
  echo '{"schema":1,"top":"t","entries":{"tagging":"yes","spend_money":{"value":"no","extra":"x"}}}' > "$A"
  L authz set delete_data no >/dev/null
  [ "$(jq -c '[.top, .entries.tagging, .entries.spend_money.extra, .entries.delete_data.value]' "$A")" = '["t","yes","x","no"]' ]
  echo '{"schema":1,"entries":[{"key":"tagging"}]}' > "$A"
  run L authz set delete_data no
  [ "$status" -ne 0 ]
  [[ "$output" == *"not overwriting"* ]]
  [ "$(cat "$A")" = '{"schema":1,"entries":[{"key":"tagging"}]}' ]
}

@test "lessons: a bad line or a bad value hides no other lesson, and nothing is lost" {
  J="$CLAUDE_CONFIG_DIR/ccxp-lessons.jsonl"
  bash "$LESSONS" add "first lesson" >/dev/null
  echo 'not json' >> "$J"
  echo '{"id":"l9","date":"d","repo":"","text":42,"promoted":""}' >> "$J"
  printf '%s' '{"id":"l50","date":"d","repo":"","text":"torn' >> "$J"
  bash "$LESSONS" add "third lesson" >/dev/null
  run bash "$LESSONS" list
  [ "$status" -eq 0 ]
  [[ "$output" == *"first lesson"* && "$output" == *"third lesson"* ]]
  [ "$(bash "$LESSONS" list --json | jq length)" = 3 ]
  run bash "$LESSONS" add "third lesson"
  [[ "$output" == "lesson exists:"* && "$output" != *"could not count"* ]]
  run bash "$LESSONS" promote l50 "somewhere"
  [ "$status" -eq 2 ]
  run bash "$LESSONS" promote l10 "a skill"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'not json' "$J")" = 1 ]
  [ "$(grep -c '"torn' "$J")" = 1 ]
  [ "$(jq -R -r 'fromjson? | select(.id == "l10") | .seen' "$J")" = 2 ]
}

@test "a write still stores a path under the profile in its portable form" {
  seed
  L decision add "keep the logs" >/dev/null
  D="$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
  edit ".next[0].context = \"$CLAUDE_CONFIG_DIR/context/a.md\" | .running[0].context = \"$CLAUDE_CONFIG_DIR/context/r.md\""
  jq ".decisions[0].context = \"$CLAUDE_CONFIG_DIR/context/d.md\"" "$D" > "$D.edit" && mv "$D.edit" "$D"
  L next add "new" >/dev/null
  L decision add "second" >/dev/null
  [ "$(jq -r '.next[0].context' "$F")" = '${CLAUDE_CONFIG_DIR}/context/a.md' ]
  [ "$(jq -r '.running[0].context' "$F")" = '${CLAUDE_CONFIG_DIR}/context/r.md' ]
  [ "$(jq -r '.decisions[0].context' "$D")" = '${CLAUDE_CONFIG_DIR}/context/d.md' ]
}

@test "two rows with one ref keep their own unknown fields" {
  seed
  edit '.done = [{ref: "n1", text: "a", note: "A"}, {ref: "n1", text: "b", note: "B"}]'
  L next add "new" >/dev/null
  [ "$(jq -r '[.done[].note] | join(",")' "$F")" = "A,B" ]
}

@test "after a ledger is set aside, no saved prompt is handed out again or overwritten" {
  mkdir -p "$CLAUDE_CONFIG_DIR/ccxp-prompts"
  echo "prompt of the old job 5" > "$CLAUDE_CONFIG_DIR/ccxp-prompts/5.md"
  printf '{"cut' > "$F"
  [ "$(L job next 2>/dev/null)" = 6 ]
  printf '{"cut' > "$F"
  L start 5 "explicit number" --no-task t --prompt-stdin <<<"the new prompt" >/dev/null 2>&1
  [ "$(cat "$CLAUDE_CONFIG_DIR/ccxp-prompts/5.md")" = "the new prompt" ]
  [ "$(cat "$CLAUDE_CONFIG_DIR"/ccxp-prompts/5.md.kept-*)" = "prompt of the old job 5" ]
}
