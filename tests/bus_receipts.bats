#!/usr/bin/env bats
# Delivery receipts of _bus/bus.sh (T20261215-266416): deliver and watch append a mechanical receipt to <bus>/receipts/ once the
# receiving session was handed a note; the sender sees "queued" or "delivered HH:MM" in read, info and the HUD cell.
# A receipt is metadata, never a note: not in any inbox, never wrapped, never wakes a session. Temp bus root, NOW pinned, TZ pinned.

load test_helper

BUS="$REPO_ROOT/_bus/bus.sh"

setup_file() {
  export BATS_NO_PARALLELIZE_WITHIN_FILE=true
}

setup() {
  umask 077
  export CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/bus"
  export HOME="$BATS_TEST_TMPDIR/h"
  P="$BATS_TEST_TMPDIR/profiles"
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work" "$BATS_TEST_TMPDIR/repo-alpha" "$BATS_TEST_TMPDIR/repo-zeta"
  export CCXP_BUS_PROFILE_DIRS="$P/prof-home:$P/prof-work"
  export NOW=2026-11-23T12:00:00Z TZ=UTC
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_SESSION CCXP_SESSIONS_DIR BUS_QUEUED_WARN_HOURS
  export CCXP_BUS_SESSION_PID="$$"
  as home init --name home >/dev/null
  as work init --name work >/dev/null
  as home deliver --register </dev/null
  as work deliver --register </dev/null
}

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
dlv() { as "$1" deliver </dev/null; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
inbox() { printf '%s' "$CCXP_BUS_ROOT/inbox/$1.jsonl"; }
rcpt() { cat "$CCXP_BUS_ROOT"/receipts/receipts-*.jsonl 2>/dev/null; }
rcpt_regular() { find "$CCXP_BUS_ROOT/receipts" -type f -name "receipts-*.jsonl" -exec cat {} +; }

@test "read: a note is queued until deliver, then delivered with the time" {
  as home send --to work "hello" >/dev/null
  run as home read
  [[ "$output" == *'age="<1m" status="queued">'* ]]
  NOW=2026-11-23T12:07:00Z dlv work >/dev/null
  run as home read
  [[ "$output" == *'status="delivered 12:07">'* ]]
  [[ "$output" != *'status="queued"'* ]]
}

@test "the receipt has the documented shape and goes to receipts/, never to an inbox" {
  as home send --to work "hello" >/dev/null
  id="$(jq -r .id "$(inbox work)")"
  dlv work >/dev/null
  [ "$(rcpt | wc -l | tr -d ' ')" = 1 ]
  [ "$(rcpt | jq -c '[.v, .kind, .note, .delivered_at]')" = "[1,\"receipt\",\"$id\",\"2026-11-23T12:00:00Z\"]" ]
  [[ "$(rcpt | jq -r .by)" == work* ]]
  [ -z "$(grep -l '"kind"' "$CCXP_BUS_ROOT"/inbox/*.jsonl "$CCXP_BUS_ROOT"/archive/*.jsonl 2>/dev/null)" ]
  [ "$(wc -l < "$(inbox work)" | tr -d ' ')" = 1 ]    # the inbox still holds just the note
  [ ! -e "$(inbox home)" ] || [ ! -s "$(inbox home)" ]
}

@test "a receipt is not a note: the sender gets no delivery, no unread and no wrapper" {
  as home send --to work "hello" >/dev/null
  dlv work >/dev/null
  run dlv home
  [ -z "$output" ]
  run as home status
  [ -z "$output" ]
  run as home status --json
  [ -z "$output" ]
  run as home read
  [ "$(grep -c '<ccxp-note ' <<<"$output")" = 1 ]      # one note (the sent one), the receipt is not rendered
  [[ "$output" != *'"kind"'* && "$output" != *receipt* ]]
}

@test "deliver twice and a replayed inbox add no second receipt" {
  as home send --to work "hello" >/dev/null
  dlv work >/dev/null
  run dlv work; [ -z "$output" ]
  [ "$(rcpt | wc -l | tr -d ' ')" = 1 ]
  rm -f "$CCXP_BUS_ROOT/cursor/work.json"              # cursor lost: the note is read again, the receipt is not repeated
  dlv work >/dev/null
  [ "$(rcpt | wc -l | tr -d ' ')" = 1 ]
}

@test "a crash between print and cursor save leaves the note queued and adds no receipt" {
  as home send --to work "once" >/dev/null
  BUS_TEST_CRASH=deliver-after-inject run as work deliver </dev/null
  [ -z "$(rcpt)" ]
  sleep 2
  BUS_LOCK_MAX_AGE=1 run as work deliver </dev/null
  [ -z "$output" ]
  [ "$(jq .offset "$CCXP_BUS_ROOT/cursor/work.json")" = "$(wc -c < "$(inbox work)" | tr -d ' ')" ]   # the second take ran: the id was a dup
  [ -z "$(rcpt)" ]
  run as home read
  [[ "$output" == *'status="queued"'* ]]
}

@test "watch hands the note over and writes the receipt too" {
  unset NOW
  out="$BATS_TEST_TMPDIR/w.out"; rcf="$BATS_TEST_TMPDIR/w.rc"
  ( set +e; BUS_WATCH_POLL=0.2 CLAUDE_CONFIG_DIR="$P/prof-work" bash "$BUS" watch </dev/null >"$out" 2>"$out.err" 3>&-; echo $? > "$rcf" ) &
  sleep 0.6
  as home send --to work "wake up" >/dev/null
  for i in $(seq 1 60); do [ -e "$rcf" ] && break; sleep 0.1; done
  [ "$(cat "$rcf")" = 2 ]
  [ "$(rcpt | wc -l | tr -d ' ')" = 1 ]
  run as home read
  [[ "$output" == *'status="delivered '* ]]
}

@test "writing a receipt changes no inbox byte, and the watcher only looks at inbox/" {
  as home send --to work "hello" >/dev/null
  size="$(wc -c < "$(inbox work)" | tr -d ' ')"
  dlv work >/dev/null
  [ "$(wc -c < "$(inbox work)" | tr -d ' ')" = "$size" ]
  [ -z "$(grep 'inotifywait' "$BUS" | grep 'receipts')" ]
}

@test "a forged receipt (bad id, bad time, bad address, a note the reader did not send) is ignored" {
  as home send --to work "hello" >/dev/null
  id="$(jq -r .id "$(inbox work)")"
  mkdir -p "$CCXP_BUS_ROOT/receipts"
  f="$CCXP_BUS_ROOT/receipts/receipts-20261123.jsonl"
  printf '%s\n' \
    "{\"v\":1,\"kind\":\"receipt\",\"note\":\"$id\",\"delivered_at\":\"yesterday\",\"by\":\"work\"}" \
    "{\"v\":1,\"kind\":\"receipt\",\"note\":\"$id\",\"delivered_at\":\"2026-11-23T12:00:00Z\",\"by\":\"Work Evil<\"}" \
    '{"v":1,"kind":"receipt","note":"bad id","delivered_at":"2026-11-23T12:00:00Z","by":"work"}' > "$f"
  run as home read
  [[ "$output" == *'status="queued"'* ]]
  [[ "$output" != *delivered* ]]
  # a valid receipt for a note home did not send does not change what home sees of its own notes
  as work send --to home "reply" >/dev/null
  idw="$(jq -r .id "$(inbox home)")"
  printf '%s\n' "{\"v\":1,\"kind\":\"receipt\",\"note\":\"$idw\",\"delivered_at\":\"2026-11-23T12:00:00Z\",\"by\":\"home\"}" >> "$f"
  run as home read
  [ "$(grep -c 'status=' <<<"$output")" = 1 ]
}

@test "the earliest receipt of a note wins" {
  as home send --to work "hello" >/dev/null
  id="$(jq -r .id "$(inbox work)")"
  mkdir -p "$CCXP_BUS_ROOT/receipts"
  printf '%s\n' \
    "{\"v\":1,\"kind\":\"receipt\",\"note\":\"$id\",\"delivered_at\":\"2026-11-23T12:30:00Z\",\"by\":\"work\"}" \
    "{\"v\":1,\"kind\":\"receipt\",\"note\":\"$id\",\"delivered_at\":\"2026-11-23T12:10:00Z\",\"by\":\"work\"}" > "$CCXP_BUS_ROOT/receipts/receipts-20261123.jsonl"
  run as home read
  [[ "$output" == *'status="delivered 12:10"'* ]]
}

@test "a note delivered on an earlier day shows the date" {
  as home send --to work "hello" >/dev/null
  NOW=2026-11-22T09:05:00Z dlv work >/dev/null
  run as home read
  [[ "$output" == *'status="delivered 11-22 09:05"'* ]]
}

@test "a queued note past BUS_QUEUED_WARN_HOURS says so, before that it is plain queued" {
  as home send --to work "hello" >/dev/null
  NOW=2026-11-23T15:00:00Z run as home read
  [[ "$output" == *'status="queued"'* ]]
  NOW=2026-11-23T17:30:00Z run as home read
  [[ "$output" == *'status="queued 5h, not picked up"'* ]]
  BUS_QUEUED_WARN_HOURS=8 NOW=2026-11-23T17:30:00Z run as home read
  [[ "$output" == *'status="queued"'* ]]
}

@test "received notes carry no status; only the sender's own notes do" {
  as home send --to work "to work" >/dev/null
  as work send --to home "to home" >/dev/null
  run as work read
  [ "$(grep -c 'status=' <<<"$output")" = 1 ]
  [[ "$output" == *'from="work"'*'status="queued"'* ]]
  [[ "$(grep 'from="home"' <<<"$output")" != *status=* ]]
}

@test "a note dropped by the receiver's allow_from stays queued" {
  jq '. + {allow_from: ["other"]}' "$P/prof-work/ccxp-bus/config.json" > "$BATS_TEST_TMPDIR/c" && cat "$BATS_TEST_TMPDIR/c" > "$P/prof-work/ccxp-bus/config.json"
  as home send --to work "dropped" >/dev/null
  dlv work >/dev/null
  [ -z "$(rcpt)" ]
  run as home read
  [[ "$output" == *'status="queued"'* ]]
}

@test "notes older than .since, or while .since is missing, and notes outside the window get no status" {
  as home send --to work "fresh" >/dev/null
  dlv work >/dev/null
  rm "$CCXP_BUS_ROOT/receipts/.since"
  run as home read
  [ "$(grep -c 'status=' <<<"$output")" = 0 ]
  printf '%s\n' 2026-11-23T12:00:01Z > "$CCXP_BUS_ROOT/receipts/.since"      # stamp is later than the note
  run as home read
  [ "$(grep -c 'status=' <<<"$output")" = 0 ]
  run as home info --json
  [ "$(jq -c '[.sent, .delivered, .queued, .queued_late]' <<<"$output")" = '[1,0,0,0]' ]
  printf '%s\n' 2026-11-23T12:00:00Z > "$CCXP_BUS_ROOT/receipts/.since"
  NOW=2026-12-20T12:00:00Z run as home read                                  # 27 days later: outside the 14 day window
  [ "$(grep -c 'status=' <<<"$output")" = 0 ]
}

@test "send stamps .since once, with the time of the first note" {
  as home send --to work a >/dev/null
  [ "$(cat "$CCXP_BUS_ROOT/receipts/.since")" = 2026-11-23T12:00:00Z ]
  NOW=2026-11-23T13:00:00Z as home send --to work b >/dev/null
  [ "$(cat "$CCXP_BUS_ROOT/receipts/.since")" = 2026-11-23T12:00:00Z ]
}

@test "info: delivered, queued and queued_late counts; read, info and status never create receipts/" {
  rm -rf "$CCXP_BUS_ROOT/receipts"
  run as home read; run as home status; run as home info --json; run as work info --json
  [ ! -e "$CCXP_BUS_ROOT/receipts" ]
  as home send --to work a >/dev/null; as home send --to work b >/dev/null
  dlv work >/dev/null
  as home send --to work c >/dev/null
  run as home info --json
  [ "$(jq -c '[.sent, .delivered, .queued, .queued_late]' <<<"$output")" = '[3,2,1,0]' ]
  NOW=2026-11-23T17:00:00Z run as home info --json
  [ "$(jq -c '[.sent, .delivered, .queued, .queued_late]' <<<"$output")" = '[3,2,1,1]' ]
  run as work info --json                                                      # the receiver sent nothing: nothing to track
  [ "$(jq -c '[.sent, .delivered, .queued]' <<<"$output")" = '[0,0,0]' ]
}

@test "a FIFO among the receipts does not block deliver" {
  as home send --to work a >/dev/null
  mkdir -p "$CCXP_BUS_ROOT/receipts"; mkfifo "$CCXP_BUS_ROOT/receipts/receipts-20261124.jsonl"   # another day: the existing-receipt check
  run timeout 10 bash -c "CLAUDE_CONFIG_DIR='$P/prof-work' bash '$BUS' deliver </dev/null"
  [ "$status" -eq 0 ]
  [[ "$(ctx <<<"$output")" == *"> a"* ]]
  [ "$(rcpt_regular | wc -l | tr -d ' ')" = 1 ]
}

@test "a FIFO named like today's receipt file does not block deliver either; the delivery still completes" {
  as home send --to work a >/dev/null
  mkdir -p "$CCXP_BUS_ROOT/receipts"; mkfifo "$CCXP_BUS_ROOT/receipts/receipts-20261123.jsonl"   # NOW is 2026-11-23: the append target
  run timeout 10 bash -c "CLAUDE_CONFIG_DIR='$P/prof-work' bash '$BUS' deliver </dev/null"
  [ "$status" -eq 0 ]
  [[ "$(ctx <<<"$output")" == *"> a"* ]]
  [ "$(jq .offset "$CCXP_BUS_ROOT/cursor/work.json")" = "$(wc -c < "$(inbox work)" | tr -d ' ')" ]   # the cursor still advanced
}

@test "info: a FIFO among the receipts is ignored and a capped receipt file marks the counts truncated" {
  as home send --to work a >/dev/null
  dlv work >/dev/null
  mkfifo "$CCXP_BUS_ROOT/receipts/receipts-20261124.jsonl"
  run timeout 10 bash -c "CLAUDE_CONFIG_DIR='$P/prof-home' bash '$BUS' info --json </dev/null"
  [ "$status" -eq 0 ]
  [ "$(jq .delivered <<<"$output")" = 1 ]
  rm "$CCXP_BUS_ROOT/receipts/receipts-20261124.jsonl"
  BUS_INFO_MAX_BYTES=10 run as home info --json
  [ "$(jq .truncated <<<"$output")" = true ]
}

@test "every receipts file is 0600 and its folder 0700; prune drops old receipt files and keeps the stamp" {
  as home send --to work a >/dev/null
  dlv work >/dev/null
  run bash -c "find '$CCXP_BUS_ROOT' -type f ! -perm 600 -o -type d ! -perm 700"
  [ -z "$output" ]
  d="$CCXP_BUS_ROOT/receipts"
  : > "$d/receipts-20261001.jsonl"
  run as work prune
  [ "$output" = "pruned 1 files" ]
  [ ! -e "$d/receipts-20261001.jsonl" ]; [ -e "$d/receipts-20261123.jsonl" ]; [ -e "$d/.since" ]
}

@test "a delivery from two mailboxes of one session writes one receipt per note" {
  sleep 300 >/dev/null 2>&1 3>&- &  PA=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
  hk() { local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
    printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit"}' "$sid" "$cwd" | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
  hk home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver --register >/dev/null
  hk work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  CCXP_BUS_SESSION_PID="$PW" CLAUDE_CONFIG_DIR="$P/prof-work" bash "$BUS" send --to home/repo-zeta "to the session" >/dev/null
  CCXP_BUS_SESSION_PID="$PW" CLAUDE_CONFIG_DIR="$P/prof-work" bash "$BUS" send --to home "to the profile" >/dev/null
  run hk home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [[ "$(ctx <<<"$output")" == *"> to the session"* && "$(ctx <<<"$output")" == *"> to the profile"* ]]
  [ "$(rcpt | wc -l | tr -d ' ')" = 2 ]
  [ "$(rcpt | jq -r .by | sort -u)" = "home/repo-zeta" ]
  run env CCXP_BUS_SESSION_PID="$PW" CLAUDE_CONFIG_DIR="$P/prof-work" bash "$BUS" read
  [ "$(grep -c 'status="delivered' <<<"$output")" = 2 ]
  kill "$PA" "$PW" 2>/dev/null || true
}

@test "a session without a slug records the bare profile as the receiver" {
  as home send --to work "hello" >/dev/null
  dlv work >/dev/null
  [[ "$(rcpt | jq -r .by)" =~ ^work(/[a-z0-9-]+)?$ ]]
}
