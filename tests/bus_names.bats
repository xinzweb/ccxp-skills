#!/usr/bin/env bats
# Bus profile name and session name (T20261213-359208): `name` renames a profile with its registry entry and mailboxes, `info` lists only
# real profiles and real anchors, and the session name is ONE key: anchor = ledger slot folder = bus address slug (also across
# `session.sh anchor` and `merge-slot`). Temp bus root, fake profiles, sleep processes as fake claude pids; never the real profile.

load test_helper

BUS="$REPO_ROOT/_bus/bus.sh"
SESS="$REPO_ROOT/_session/session.sh"

setup_file() { export BATS_NO_PARALLELIZE_WITHIN_FILE=true; }

setup() {
  umask 077
  export CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/bus"
  export HOME="$BATS_TEST_TMPDIR/h"
  P="$BATS_TEST_TMPDIR/profiles"
  mkdir -p "$HOME" "$P/prof-home" "$P/prof-work" "$BATS_TEST_TMPDIR/Repo_Two" "$BATS_TEST_TMPDIR/pointer" "$BATS_TEST_TMPDIR/ccxp-skills"
  export CCXP_BUS_PROFILE_DIRS="$P/prof-home:$P/prof-work"
  export NOW=2026-11-23T12:00:00Z
  unset CCXP_BUS_NAME CCXP_BUS_SESSION CLAUDE_CONFIG_DIR BUS_TEST_CRASH CCXP_BUS_SESSION_PID CCXP_SESSION CCXP_SESSIONS_DIR CCXP_ANCHOR CCXP_SESSION_PID
  as home init --name ccxp >/dev/null
  as work init --name work >/dev/null
  sleep 300 >/dev/null 2>&1 3>&- &  PA=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PB=$!
  sleep 300 >/dev/null 2>&1 3>&- &  PW=$!
}

teardown() { local p; for p in "${PA:-}" "${PB:-}" "${PW:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; return 0; }

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
hook() {
  local a="$1" pid="$2" sid="$3" cwd="$4"; shift 4
  printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit"}' "$sid" "$cwd" \
    | CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"
}
cli() { local a="$1" pid="$2"; shift 2; CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
sess() { local a="$1" pid="$2"; shift 2; CCXP_SESSION_PID="$pid" CCXP_BUS_SESSION_PID="$pid" CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$SESS" "$@" </dev/null; }
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty'; }
agents() { jq -r "$1" "$CCXP_BUS_ROOT/agents.json"; }
isolate() { mkdir -p "$P/prof-$1/ccxp-sessions"; : > "$P/prof-$1/ccxp-sessions/.isolation"; }
slots() { ls -1 "$P/prof-$1/ccxp-sessions" | while read -r d; do [ -d "$P/prof-$1/ccxp-sessions/$d" ] && echo "$d"; done | sort | paste -sd, -; }

@test "name prints this profile's name; an unconfigured profile exits 3" {
  run as home name
  [ "$status" -eq 0 ]; [ "$output" = ccxp ]
  mkdir -p "$P/prof-new"
  run as new name
  [ "$status" -eq 3 ]
}

@test "name renames the profile and carries the registry entry, the session mailbox and its cursor over" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  cli work "$PW" send --to ccxp/pointer "before the rename" >/dev/null
  run as home name home
  [ "$status" -eq 0 ]
  [ "$(jq -r .name "$P/prof-home/ccxp-bus/config.json")" = home ]
  [ "$(agents 'has("ccxp")')" = false ]; [ "$(agents '.home.sessions | keys | join(",")')" = pointer ]
  [ -f "$CCXP_BUS_ROOT/inbox/home.pointer.jsonl" ]; [ ! -e "$CCXP_BUS_ROOT/inbox/ccxp.pointer.jsonl" ]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver
  [[ "$(ctx <<<"$output")" == *"> before the rename"* ]]
  run cli home "$PA" info
  [ "$(jq -r .address <<<"$output")" = home/pointer ]
}

@test "after a rename info is never empty for a registered session" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  as home name home >/dev/null
  run cli home "$PA" info
  [ "$status" -eq 0 ]; [ -n "$output" ]
  [ "$(jq -r .name <<<"$output")" = home ]
}

@test "init --name on a configured profile is a rename too" {
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  as home init --name home >/dev/null
  [ "$(agents 'has("ccxp")')" = false ]; [ "$(agents 'has("home")')" = true ]
}

@test "name refuses a name another profile uses (exit 7), a bad name and an email; nothing changes" {
  run as home name work
  [ "$status" -eq 7 ]
  run as home name "Me@example.com"
  [ "$status" -eq 2 ]
  run as home name "UPPER"
  [ "$status" -eq 2 ]
  [ "$(jq -r .name "$P/prof-home/ccxp-bus/config.json")" = ccxp ]
}

@test "name refuses a name registered by another live profile" {
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  jq '.work.profile_id = "deadbeef"' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && mv "$BATS_TEST_TMPDIR/a.json" "$CCXP_BUS_ROOT/agents.json"
  rm "$P/prof-work/ccxp-bus/config.json"   # its config is gone, only the live registration is left
  run as home name work
  [ "$status" -eq 7 ]
  [ "$(jq -r .name "$P/prof-home/ccxp-bus/config.json")" = ccxp ]
}

@test "info lists only real profiles as others and counts the stale registrations" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  jq '.pointer = {last_seen: "2026-11-22T12:00:00Z", pid: 1} | .reachy = {last_seen: "2026-11-21T12:00:00Z"}' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && mv "$BATS_TEST_TMPDIR/a.json" "$CCXP_BUS_ROOT/agents.json"
  run cli home "$PA" info
  [ "$(jq -r '.others | map(.name) | join(",")' <<<"$output")" = work ]
  [ "$(jq -r .stale <<<"$output")" = 2 ]
}

@test "info hides a dead session entry that is no anchor of the profile; a live or real anchor stays" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  jq '.ccxp.sessions.home = {pid: 1, last_seen: "2026-11-22T12:00:00Z"}' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && mv "$BATS_TEST_TMPDIR/a.json" "$CCXP_BUS_ROOT/agents.json"
  run cli home "$PA" info
  [ "$(jq -r '.sessions | map(.session) | join(",")' <<<"$output")" = pointer ]
  [ "$(jq -r .stale <<<"$output")" = 1 ]
}

@test "prune --registry drops stale registrations only; real profiles and live sessions stay" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  jq '.reachy = {last_seen: "2026-11-21T12:00:00Z", pid: 1} | .ccxp.sessions.home = {pid: 1, last_seen: "2026-11-22T12:00:00Z"}' "$CCXP_BUS_ROOT/agents.json" > "$BATS_TEST_TMPDIR/a.json" && mv "$BATS_TEST_TMPDIR/a.json" "$CCXP_BUS_ROOT/agents.json"
  run as home prune --registry
  [[ "$output" == *"reachy"* ]]; [[ "$output" == *"ccxp/home"* ]]
  [ "$(agents 'keys | join(",")')" = "ccxp,work" ]
  [ "$(agents '.ccxp.sessions | keys | join(",")')" = pointer ]
}

@test "one name: the default anchor, the ledger slot folder and the bus address slug are the same key" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/Repo_Two" deliver --register >/dev/null
  run cli home "$PA" whoami --json
  [ "$(jq -r .session <<<"$output")" = repo-two ]
  [ "$(jq -r .anchor <<<"$output")" = repo-two ]
  [ "$(jq -r .slot <<<"$output")" = repo-two ]
  [ "$(jq -r .one_name <<<"$output")" = true ]
  [ "$(jq -r .address <<<"$output")" = ccxp/repo-two ]
  [ "$(slots home)" = repo-two ]
  [ "$(agents '.ccxp.sessions | keys | join(",")')" = repo-two ]
  run cli home "$PA" whoami
  [ "${lines[0]}" = ccxp/repo-two ]
}

@test "one name: an anchor that is not a bus-safe key is refused (no bus-only label)" {
  isolate home
  run sess home "$PA" register --session s1 --pid "$PA" --cwd "$BATS_TEST_TMPDIR/pointer" --anchor "Has_Upper"
  [[ "$output" == *"ignoring invalid"* ]] || [ "$(jq -r .anchor "$P/prof-home/ccxp-sessions/s1.json")" = pointer ]
  [ "$(jq -r .anchor "$P/prof-home/ccxp-sessions/s1.json")" = pointer ]
  run sess home "$PA" anchor "Has_Upper"
  [ "$status" -eq 2 ]
  run sess home "$PA" anchor "$(printf 'x%.0s' $(seq 1 33))"
  [ "$status" -eq 2 ]
}

@test "session anchor rename: the slot folder, the bus address and the unread mailbox all follow to the new name" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  hook work "$PW" sess-w "$BATS_TEST_TMPDIR" deliver --register >/dev/null
  cli work "$PW" send --to ccxp/pointer "unread across the rename" >/dev/null
  run sess home "$PA" anchor reachy-mini
  [ "$status" -eq 0 ]
  [ "$(slots home)" = reachy-mini ]
  run hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver
  [[ "$(ctx <<<"$output")" == *"> unread across the rename"* ]]
  [ "$(agents '.ccxp.sessions | keys | join(",")')" = reachy-mini ]
  [ ! -e "$CCXP_BUS_ROOT/inbox/ccxp.pointer.jsonl" ]
  run cli home "$PA" whoami --json
  [ "$(jq -r .address <<<"$output")" = ccxp/reachy-mini ]; [ "$(jq -r .slot <<<"$output")" = reachy-mini ]; [ "$(jq -r .one_name <<<"$output")" = true ]
  run cli work "$PW" send --to ccxp/reachy-mini "by the new name"
  [ "$status" -eq 0 ]
}

@test "merge-slot: the surviving session keeps one name (slot = address); the merged-away name is a dead anchor, not a live address" {
  isolate home
  hook home "$PA" sess-a "$BATS_TEST_TMPDIR/pointer" deliver --register >/dev/null
  hook home "$PB" sess-b "$BATS_TEST_TMPDIR/ccxp-skills" deliver --register >/dev/null
  kill "$PB"; wait "$PB" 2>/dev/null || true
  D="$P/prof-home/ccxp-sessions"
  printf '{"schema":5,"running":[],"next":[{"ref":"n1","text":"x","context":"","added_at":"x"}],"done":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":1,"s":0,"k":0}}' > "$D/ccxp-skills/ledger.json"
  printf '{"schema":5,"running":[],"next":[],"done":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":0,"s":0,"k":0}}' > "$D/pointer/ledger.json"
  chmod 600 "$D"/*/ledger.json
  run sess home "$PA" merge-slot ccxp-skills pointer
  [ "$status" -eq 0 ]
  run cli home "$PA" whoami --json
  [ "$(jq -r .address <<<"$output")" = ccxp/pointer ]; [ "$(jq -r .slot <<<"$output")" = pointer ]; [ "$(jq -r .one_name <<<"$output")" = true ]
  [ "$(jq -r '.next | length' "$D/pointer/ledger.json")" = 1 ]
  run cli home "$PA" info
  [ "$(jq -r '.sessions[] | select(.session == "ccxp-skills") | .live' <<<"$output")" = false ]
  [ "$(jq -r '.sessions[] | select(.you) | .session' <<<"$output")" = pointer ]
}

@test "a rename keeps allow_from, retention_days and the label" {
  jq '. + {allow_from: ["work"], retention_days: 3, label: "Mine"}' "$P/prof-home/ccxp-bus/config.json" > "$BATS_TEST_TMPDIR/c.json" && mv "$BATS_TEST_TMPDIR/c.json" "$P/prof-home/ccxp-bus/config.json"
  as home name home >/dev/null
  [ "$(jq -c '[.name, .allow_from, .retention_days, .label]' "$P/prof-home/ccxp-bus/config.json")" = '["home",["work"],3,"Mine"]' ]
}

@test "the folder-derived name passes the same validation as init --name, and anchor, slot and address still agree (auto-registration)" {
  for f in .claude-home .claude-work .claude .Side-Job .claude-x_y; do
    n="$(CLAUDE_CONFIG_DIR="$P/$f" bash -c ". '$BUS'; bus_folder_name '$f'")"
    [[ "$n" =~ ^[a-z0-9-]{1,32}$ ]]
  done
  [ "$(bash -c ". '$BUS'; bus_folder_name .claude-home")" = home ]
  [ "$(bash -c ". '$BUS'; bus_folder_name .claude")" = claude ]
  [ -z "$(bash -c ". '$BUS'; bus_folder_name 'me@example.com'")" ]
  mkdir -p "$P/.claude-solo" "$BATS_TEST_TMPDIR/solo-repo"
  printf '{"session_id":"s1","cwd":"%s","hook_event_name":"SessionStart"}' "$BATS_TEST_TMPDIR/solo-repo" \
    | CCXP_VIA_CCX=1 CCXP_BUS_SESSION_PID="$PA" CLAUDE_CONFIG_DIR="$P/.claude-solo" bash "$BUS" deliver --register >/dev/null
  run env CCXP_VIA_CCX=1 CCXP_BUS_SESSION_PID="$PA" CLAUDE_CONFIG_DIR="$P/.claude-solo" bash "$BUS" whoami --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.profile, .session, .anchor, .slot, .one_name] | join(",")' <<<"$output")" = solo,solo-repo,solo-repo,solo-repo,true ]
}
