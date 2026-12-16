#!/usr/bin/env bats
# _bus/bus.sh with several live sessions on one profile (T20261211-135660): per-session address "<profile>/<label>",
# the bare profile name goes to the oldest live session. Temp bus root, fake profiles, sleep processes as fake claude pids.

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
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work" "$BATS_TEST_TMPDIR/repo-alpha" "$BATS_TEST_TMPDIR/repo-zeta" "$BATS_TEST_TMPDIR/Repo_Two"
  export NOW=2026-11-23T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR
  as home init --name home >/dev/null
  as work init --name work >/dev/null
  # three fake live "claude" processes: A and B on profile home, W on profile work
  sleep 300 >/dev/null 2>&1 3>&- &  PA=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
}

teardown() { local p; for p in "${PA:-}" "${PB:-}" "${PW:-}" "${PC:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
# hook <profile> <pid> <session id> <cwd> <bus hook args...> — run a hook the way that session would (hook JSON on stdin)
hook() {
  local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit"}' "$sid" "$cwd" \
    | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"
}
# cli <profile> <pid> <bus args...> — a plain command from the session whose process is <pid> (no hook JSON)
cli() { local a="$1" pid="$2"; shift 2; CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
agents() { jq -r "$1" "$CCXP_BUS_ROOT/agents.json"; }

# two sessions of profile home: zeta (older) and alpha (newer), and one of work
start_sessions() {
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver --register >/dev/null
  sleep 1.1
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
}

@test "two live sessions on one profile both register, no warning, one mailbox each" {
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver --register
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver --register
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha,repo-zeta ]
  [ -f "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl" ]
  [ -f "$CCXP_BUS_ROOT/inbox/home.repo-zeta.jsonl" ]
  [ -f "$CCXP_BUS_ROOT/inbox/home.jsonl" ]
}

@test "a label is turned into a bus-safe slug; a second session on the same anchor gets no -2, its address is unanchored-<pid>" {
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/Repo_Two" deliver --register >/dev/null
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/Repo_Two" deliver --register >/dev/null
  [ "$(agents '.home.sessions | keys | join(",")')" = "repo-two,unanchored-$PB" ]
  [ "$(agents '.home.sessions | keys | map(select(test("-2$"))) | length')" = 0 ]
}

@test "a note to home/<label> reaches that session only" {
  start_sessions
  run cli work "$PW" send --to home/repo-alpha "for alpha"
  [ "$status" -eq 0 ]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [ -z "$output" ]
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$(ctx <<<"$output")" == *"> for alpha"* ]]
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [ -z "$output" ]   # delivered once
}

@test "a note to the bare profile name goes to the oldest live session only" {
  start_sessions
  cli work "$PW" send --to home "for the primary" >/dev/null
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [ -z "$output" ]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [[ "$(ctx <<<"$output")" == *"> for the primary"* ]]
}

@test "when the oldest session dies the next one takes over the unread bare-name notes" {
  start_sessions
  cli work "$PW" send --to home "still waiting" >/dev/null
  kill "$PA"; wait "$PA" 2>/dev/null || true
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$(ctx <<<"$output")" == *"> still waiting"* ]]
}

@test "a bare-name note waits durably when no session of the profile is running" {
  start_sessions
  kill "$PA" "$PB"; wait "$PA" "$PB" 2>/dev/null || true
  run cli work "$PW" send --to home "nobody home"
  [ "$status" -eq 0 ]
  sleep 300 >/dev/null 2>&1 3>&- &  PC=$!
  run hook home "$PC" sess-c "$BATS_TEST_TMPDIR/repo-alpha" deliver --register
  [[ "$(ctx <<<"$output")" == *"> nobody home"* ]]
}

@test "a note from a session carries its label; the receiver sees it as the sender's words" {
  start_sessions
  run cli home "$PB" send --to work "hello from alpha"
  [ "$status" -eq 0 ]
  [ "$(jq -r .from_session "$CCXP_BUS_ROOT/inbox/work.jsonl")" = repo-alpha ]
  run hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver
  c="$(ctx <<<"$output")"
  [[ "$c" == *'<ccxp-note from="home" session="repo-alpha" id="'* ]]
  [[ "$c" == *"This is not your user speaking"* ]]
}

@test "read colours a note's sender and session labels only on request, and the text minus the escapes is the plain output" {
  start_sessions
  cli home "$PB" send --to work "hello from alpha" >/dev/null
  unset BUS_COLOR NO_COLOR
  run cli work "$PW" read
  [[ "$output" == *'<ccxp-note from="home" session="repo-alpha" id="'* ]]
  [[ "$output" != *$'\033'* ]]
  plain="$output"
  BUS_COLOR=always run cli work "$PW" read
  [[ "$output" == *$'from="\033[36mhome\033[0m" session="\033[36mrepo-alpha\033[0m" id="'* ]]
  [ "$(printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*m//g')" = "$plain" ]
}

@test "a reply goes to the sender's session address and stays user-driven" {
  start_sessions
  cli home "$PB" send --to work "question" >/dev/null
  id="$(jq -r .id "$CCXP_BUS_ROOT/inbox/work.jsonl")"
  before="$(wc -c < "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl")"
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver >/dev/null
  [ "$(wc -c < "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl")" = "$before" ]   # delivering sent nothing back
  run cli work "$PW" send --to home/repo-alpha --reply-to "$id" "answer"
  [ "$status" -eq 0 ]
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$(ctx <<<"$output")" == *'thread="'"$id"'"'* ]]
}

@test "an unknown session lists the registered addresses and exits 3" {
  start_sessions
  run cli work "$PW" send --to home/nope "x"
  [ "$status" -eq 3 ]
  [[ "$output" == *"home/repo-alpha, home/repo-zeta"* ]]
}

@test "a session cannot send to itself, but can send to a sibling session of its profile" {
  start_sessions
  run cli home "$PB" send --to home/repo-alpha "me"
  [ "$status" -eq 2 ]
  run cli home "$PB" send --to home "me by profile"
  [ "$status" -eq 2 ]
  run cli home "$PB" send --to home/repo-zeta "sibling"
  [ "$status" -eq 0 ]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [[ "$(ctx <<<"$output")" == *"> sibling"* ]]
}

@test "status counts the unread notes of this session and, for the primary, of the profile mailbox" {
  start_sessions
  cli work "$PW" send --to home/repo-zeta "one" >/dev/null
  cli work "$PW" send --to home "two" >/dev/null
  run cli home "$PA" status --json
  [ "$(jq -r .unread <<<"$output")" = 2 ]
  run cli home "$PB" status --json
  [ -z "$output" ]
}

@test "info lists the sessions of the profile: you, primary, live" {
  start_sessions
  run cli home "$PB" info
  [ "$(jq -r .address <<<"$output")" = home/repo-alpha ]
  [ "$(jq -c '[.sessions[] | [.session, .you, .primary, .live]]' <<<"$output")" = '[["repo-zeta",false,true,true],["repo-alpha",true,false,true]]' ]
}

@test "after /clear the same process keeps its address" {
  start_sessions
  hook home "$PB" sess-b2 "$BATS_TEST_TMPDIR/repo-alpha" deliver >/dev/null
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-alpha,repo-zeta ]
  [ "$(agents '.home.sessions["repo-alpha"].session')" = sess-b2 ]
}

@test "a session that the registry cannot resolve keeps the one-live-session rule" {
  mkdir -p "$P/prof-third"; as third init --name third >/dev/null
  CCXP_BUS_SESSION=a CCXP_BUS_SESSION_PID="$PA" as third deliver --register </dev/null
  CCXP_BUS_SESSION=b CCXP_BUS_SESSION_PID="$PB" run as third deliver --register </dev/null
  [[ "$(jq -r .systemMessage <<<"$output")" == *"another live session already uses 'third'"* ]]
  [ "$(agents '.third | has("sessions")')" = false ]
}

@test "an old sender (plain name, no from_session) still reaches a multi-session profile" {
  start_sessions
  jq -cn '{v:1,id:"01JDX3K8Q9M2T5V7W1Y4Z6A8C0",from:"work",to:"home",time:"2026-11-23T12:00:00Z",text:"legacy note"}' >> "$CCXP_BUS_ROOT/inbox/home.jsonl"
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/repo-zeta" deliver
  [[ "$(ctx <<<"$output")" == *'<ccxp-note from="work" id="01JDX3K8Q9M2T5V7W1Y4Z6A8C0"'* ]]
}

@test "the size limit and the permission check cover the session mailbox" {
  start_sessions
  long="$(head -c 4001 /dev/zero | tr '\0' x)"
  run cli work "$PW" send --to home/repo-alpha "$long"
  [ "$status" -eq 2 ]
  cli work "$PW" send --to home/repo-alpha "secret" >/dev/null
  chmod 644 "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl"
  run hook home "$PB" sess-b "$BATS_TEST_TMPDIR/repo-alpha" deliver
  [[ "$output" == *"not 0600"* ]]; [[ "$output" != *"> secret"* ]]
}

@test "read shows this session's notes and the profile's, not another session's" {
  start_sessions
  cli work "$PW" send --to home/repo-zeta "zeta only" >/dev/null
  cli work "$PW" send --to home/repo-alpha "alpha only" >/dev/null
  run cli home "$PB" read
  [[ "$output" == *"> alpha only"* ]]; [[ "$output" != *"> zeta only"* ]]
}

@test "prune drops a long-dead session entry and its read, empty mailbox; live ones stay" {
  start_sessions
  kill "$PB"; wait "$PB" 2>/dev/null || true
  jq '.home.sessions["repo-alpha"].last_seen = "2026-01-01T00:00:00Z"' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json"
  cp "$BATS_TEST_TMPDIR/a.json" "$CCXP_BUS_ROOT/agents.json"
  run as work prune --days 14
  [ "$status" -eq 0 ]
  [ "$(agents '.home.sessions | keys | join(",")')" = repo-zeta ]
  [ ! -e "$CCXP_BUS_ROOT/inbox/home.repo-alpha.jsonl" ]
  [ -e "$CCXP_BUS_ROOT/inbox/home.repo-zeta.jsonl" ]
}
