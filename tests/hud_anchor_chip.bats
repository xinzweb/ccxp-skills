#!/usr/bin/env bats
# HUD anchor chip (T20261212-121402; design T20261212-346166 section 7): `anchor · repo` when the active repo differs from the
# anchor, the anchor alone otherwise, `unanchored` for a refused record. A registry file read: no session.sh spawn.
# Scratch dirs only; never the real profile.

load test_helper
LIB="$REPO_ROOT/hud/scripts/hud-lib.sh"

setup() {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg"
  mkdir -p "$CCXP_SESSIONS_DIR"
  unset CCXP_PROFILE_DIR
}

rec() { # <id> <anchor> <status> <active_repo> [aliases-json]
  jq -n --arg id "$1" --arg a "$2" --arg s "$3" --arg r "$4" --argjson al "${5:-[]}" \
    '{schema: 1, session: $id, label: $a, slot: $a, anchor: $a, anchor_status: $s, active_repo: $r, aliases: $al}' > "$CCXP_SESSIONS_DIR/$1.json"
}
chip() { bash -c "source '$LIB'; sl-anchor-chip '$1'"; }

@test "chip: anchor alone when there is no switch or the active repo equals the anchor" {
  rec s1 pointer bound ""; rec s2 lsc-pa bound lsc-pa
  [ "$(chip s1)" = "pointer" ]
  [ "$(chip s2)" = "lsc-pa" ]
}

@test "chip: anchor · repo when the active repo differs" {
  rec s1 pointer bound lsc-pa
  [ "$(chip s1)" = "pointer · lsc-pa" ]
}

@test "chip: a refused record reads unanchored, whatever else it holds" {
  rec s1 "" refused lsc-pa
  [ "$(chip s1)" = "unanchored" ]
}

@test "chip: found through an alias (--resume, /clear); nothing for an unknown id, no id or no registry" {
  rec s1 pointer bound lsc-pa '["old-id"]'
  [ "$(chip old-id)" = "pointer · lsc-pa" ]
  [ -z "$(chip nobody)" ]
  [ -z "$(chip '')" ]
  CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/none" run chip s1
  [ -z "$output" ]
}

@test "chip: a record with no anchor and no refusal (legacy) shows nothing" {
  rec s1 "" "" ""
  [ -z "$(chip s1)" ]
}

@test "chip: the function reads the record directly and never spawns session.sh" {
  body="$(sed -n '/^sl-anchor-chip()/,/^}/p' "$LIB")"
  [ -n "$body" ]
  [[ "$body" != *session.sh* ]]
}

@test "hud-data emits anchor_chip from the record, follows /repo switch, and omits it without a record" {
  export HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/hb" HUD_NIGHTLY_OFF=1 HUD_TREND_OFF=1 CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/l.json"
  export LAST_INPUT_STATE_DIR="$BATS_TEST_TMPDIR/li" HUD_CI_STATE_DIR="$BATS_TEST_TMPDIR/ci" HUD_VERSION_STATE_DIR="$BATS_TEST_TMPDIR/v"
  export HUD_VERSION_REMOTE="$BATS_TEST_TMPDIR/nope" HUD_QUEUE_STATE_DIR="$BATS_TEST_TMPDIR/q"
  isolate_claimant_state
  mkdir -p "$BATS_TEST_TMPDIR/cwd"
  hud() { printf '{"cwd":"%s","session_id":"%s"}' "$BATS_TEST_TMPDIR/cwd" "$1" | bash "$REPO_ROOT/hud/scripts/hud-data.sh"; }
  rec s1 pointer bound ""
  [ "$(hud s1 | jq -r '.anchor_chip')" = "pointer" ]
  rec s1 pointer bound lsc-pa
  [ "$(hud s1 | jq -r '.anchor_chip')" = "pointer · lsc-pa" ]
  [ "$(hud other | jq -r '.anchor_chip // "absent"')" = "absent" ]
}
