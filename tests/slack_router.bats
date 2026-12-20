#!/usr/bin/env bats
# /slack router and the deprecated aliases it replaced (T20261220-277266, router recipe).

load test_helper

PAIRS="
  send slack
  replies slack-check-reply
"

fm_line() { # fm_line <file> <key>: the frontmatter value
  awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} index($0,k":")==1{sub(k": *","");print;exit}' "$1"
}

@test "router: /slack holds only the verb table and each verb file exists" {
  R="$REPO_ROOT/slack/SKILL.md"
  [ "$(fm_line "$R" name)" = "slack" ]
  [[ "$(fm_line "$R" description)" == *"Use when the user explicitly asks"* || "$(fm_line "$R" description)" == *"Use when on macOS"* ]]
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ -f "$REPO_ROOT/slack/verbs/$verb.md" ]
    grep -q "verbs/$verb.md" "$R"
  done
  [ "$(wc -c < "$R")" -lt 4000 ]
}

@test "router: the verb table is not printed by any verb file" {
  ! grep -ql 'No verb: print the table' "$REPO_ROOT"/slack/verbs/*.md
}

@test "alias: every old skill is a thin forwarder that runs the shared notice first" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "slack" ] && continue
    A="$REPO_ROOT/$old/SKILL.md"
    [ "$(fm_line "$A" name)" = "$old" ]
    [[ "$(fm_line "$A" description)" == *"Use when the user types /$old: deprecated alias for /slack $verb, use /slack $verb instead"* ]]
    grep -q "_alias/notice.sh $old slack $verb" "$A"
    grep -q "slack/verbs/$verb.md" "$A"
    n1="$(grep -n 'notice.sh' "$A" | head -1 | cut -d: -f1)"
    n2="$(grep -n 'verbs/' "$A" | tail -1 | cut -d: -f1)"
    [ "$n1" -lt "$n2" ]
    [ "$(wc -l < "$A")" -le 25 ]
  done
}

@test "alias: the notice each alias prints is the shared sentence" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "slack" ] && continue
    run bash "$REPO_ROOT/_alias/notice.sh" "$old" slack "$verb"
    [ "$status" -eq 0 ]
    [ "$output" = "/$old is deprecated, use /slack $verb instead; it will be removed in the next major release." ]
  done
}

@test "registry: each alias has a DEPRECATIONS row naming the removal task" {
  echo "$PAIRS" | while read -r verb old; do
    [ -n "$verb" ] || continue
    [ "$old" = "slack" ] && continue
    row="$(grep -E "^\\| $old-alias \\|" "$REPO_ROOT/dev/DEPRECATIONS.md")"
    [ -n "$row" ]
    [[ "$row" == *"T20261220-170310"* ]]
  done
}

@test "routing: a first word that is not a verb is send, no arguments print the table" {
  R="$REPO_ROOT/slack/SKILL.md"
  grep -q 'No arguments: print the table above and stop' "$R"
  grep -q 'First word is `send` or `replies`' "$R"
  grep -q 'Any other first word (a message, or `--channel`): the verb is `send`' "$R"
  # the 10.0.0 form is advertised and the old "unknown verb prints the table" rule is gone
  [[ "$(fm_line "$R" argument-hint)" == *"[--channel <name>] <message>"* ]]
  ! grep -qi 'unknown verb' "$R"
}

@test "routing: send.md keeps the default webhook and the whitelist rules, and documents the bare form" {
  S="$REPO_ROOT/slack/verbs/send.md"
  grep -q 'No `--channel` at all (the default) uses the plain `SLACK_WEBHOOK_URL`' "$S"
  grep -q 'No `--channel` (the default webhook) is never gated' "$S"
  grep -q 'the bare 10.0.0 form, no verb word: `hello world` or `--channel cloud hello`' "$S"
}

@test "routing: the bare 10.0.0 form posts through slack-send.sh (mocked webhook), default and whitelisted channel" {
  curl() { local p=""; while [[ $# -gt 0 ]]; do case "$1" in -d) p="$2"; shift 2 ;; *) shift ;; esac; done; printf '%s' "$p" > "$BATS_TEST_TMPDIR/payload.json"; printf '200'; }
  export -f curl
  export SLACK_WEBHOOK_URL="https://hooks.slack.com/services/TEST"
  export SLACK_WEBHOOK_URL_FOO="https://hooks.slack.com/services/FOO"
  export SLACK_CHANNELS_FILE="$BATS_TEST_TMPDIR/allow"
  printf 'foo\n' > "$SLACK_CHANNELS_FILE"
  run bash "$REPO_ROOT/slack/scripts/slack-send.sh" hello world
  [ "$status" -eq 0 ]
  grep -q 'hello world' "$BATS_TEST_TMPDIR/payload.json"
  rm -f "$BATS_TEST_TMPDIR/payload.json"
  run bash "$REPO_ROOT/slack/scripts/slack-send.sh" --channel foo hi foo
  [ "$status" -eq 0 ]
  grep -q 'hi foo' "$BATS_TEST_TMPDIR/payload.json"
  rm -f "$BATS_TEST_TMPDIR/payload.json"
  export SLACK_WEBHOOK_URL_NOPE="https://hooks.slack.com/services/NOPE"
  run bash "$REPO_ROOT/slack/scripts/slack-send.sh" --channel nope x
  [ "$status" -eq 1 ]
  [[ "$output" == *"whitelist"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/payload.json" ]
}
