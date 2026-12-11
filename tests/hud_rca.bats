#!/usr/bin/env bats
# Tests for hud/scripts/hud-rca.sh and the `rca` key of hud-data.sh (T20261211-217400). Temp files only:
# the alert-state file lives under CCXP_ALERTS_DIR in the test tmpdir, never the developer's profile.

load test_helper
RCA="$REPO_ROOT/hud/scripts/hud-rca.sh"
HUD="$REPO_ROOT/hud/scripts/hud-data.sh"
NOW=1800000000

setup() {
  export CCXP_ALERTS_DIR="$BATS_TEST_TMPDIR/alerts" CCXP_ALERTS_NOW=$NOW
  mkdir -p "$CCXP_ALERTS_DIR"
  TAB=$'\t'
}

# $1 minutes ago, $2 state, $3 run id or -, $4 workflow or -
_line() { printf '%s.000100\t%s\t%s\t%s\t%s\n' $((NOW - $1 * 60)) "$2" "$3" "$4" "$NOW" >>"$CCXP_ALERTS_DIR/alerts.tsv"; }
_rca() { bash "$RCA" "$@"; }

@test "no state file: null" {
  run _rca 30
  [ "$status" -eq 0 ]
  [ "$output" = null ]
}

@test "empty state file: null" {
  : >"$CCXP_ALERTS_DIR/alerts.tsv"
  run _rca 30
  [ "$output" = null ]
}

@test "counts: total, done, unhandled by state and grace" {
  _line 5 reported 101 build.yml      # inside the grace: not unhandled yet
  _line 45 reported 102 build.yml     # past the grace
  _line 90 unhandled 103 nightly.yml  # past the grace
  _line 90 running 104 nightly.yml    # running never counts
  _line 200 done 105 build.yml
  run _rca 30
  [ "$status" -eq 0 ]
  [ "$(jq -r .total <<<"$output")" = 5 ]
  [ "$(jq -r .done <<<"$output")" = 1 ]
  [ "$(jq -r .unhandled <<<"$output")" = 2 ]
}

@test "grace boundary: exactly at the grace is not yet unhandled" {
  _line 30 reported 1 w.yml
  [ "$(_rca 30 | jq -r .unhandled)" = 0 ]
  [ "$(_rca 29 | jq -r .unhandled)" = 1 ]
}

@test "grace is clamped; a non-number means 30" {
  _line 45 reported 1 w.yml
  [ "$(_rca abc | jq -r .unhandled)" = 1 ]
  [ "$(_rca 99999 | jq -r .unhandled)" = 0 ]
  [ "$(_rca -5 | jq -r .unhandled)" = 1 ]
  [ "$(_rca 0 | jq -r .unhandled)" = 1 ]
}

@test "items are newest first with age in minutes; dash means empty" {
  _line 120 done 7 old.yml
  _line 10 reported - -
  run _rca 30
  [ "$(jq -r '.items[0].age' <<<"$output")" = 10 ]
  [ "$(jq -r '.items[0].run' <<<"$output")" = "" ]
  [ "$(jq -r '.items[0].workflow' <<<"$output")" = "" ]
  [ "$(jq -r '.items[0].state' <<<"$output")" = reported ]
  [ "$(jq -r '.items[1].run' <<<"$output")" = 7 ]
  [ "$(jq -r '.items[1].workflow' <<<"$output")" = old.yml ]
  [ "$(jq -r '.items[1].age' <<<"$output")" = 120 ]
  [[ "$(jq -r '.items[0].ts' <<<"$output")" =~ ^[0-9]+\.[0-9]+$ ]]
}

@test "items are capped at 20, counts are not" {
  local i
  for i in $(seq 1 25); do _line "$i" done 1 w.yml; done
  run _rca 30
  [ "$(jq -r '.items | length' <<<"$output")" = 20 ]
  [ "$(jq -r .total <<<"$output")" = 25 ]
}

@test "lines older than 7 days are not counted" {
  _line $((8 * 24 * 60)) reported 1 w.yml
  run _rca 30
  [ "$output" = null ]
}

@test "unknown states and malformed lines are dropped" {
  _line 40 bogus 1 w.yml
  printf 'garbage\n' >>"$CCXP_ALERTS_DIR/alerts.tsv"
  _line 40 reported 2 w.yml
  run _rca 30
  [ "$(jq -r .total <<<"$output")" = 1 ]
}

@test "an alert ts in the future gives age 0" {
  printf '%s.000100\treported\t1\tw.yml\t%s\n' $((NOW + 600)) "$NOW" >>"$CCXP_ALERTS_DIR/alerts.tsv"
  run _rca 30
  [ "$(jq -r '.items[0].age' <<<"$output")" = 0 ]
}

@test "CCXP_ALERTS=0 turns it off" {
  _line 40 reported 1 w.yml
  CCXP_ALERTS=0 run _rca 30
  [ "$output" = null ]
}

# --- hud-data.sh wiring ------------------------------------------------------------------------

_hud() { # $1 extra stdin json fragment (e.g. ,"rca_grace_minutes":10)
  local repo="$BATS_TEST_TMPDIR/r"
  mkdir -p "$repo/dev/TODO" && git -C "$repo" init -q -b main 2>/dev/null
  printf '{"cwd":"%s","session_id":"s"%s}' "$repo" "${1:-}" |
    HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/b" HUD_QUEUE_STATE_DIR="$BATS_TEST_TMPDIR/q" HUD_NIGHTLY_OFF=1 HUD_TREND_OFF=1 \
      CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/l.json" LAST_INPUT_STATE_DIR="$BATS_TEST_TMPDIR/li" HUD_VERSION_STATE_DIR="$BATS_TEST_TMPDIR/v" \
      HUD_VERSION_REMOTE="$BATS_TEST_TMPDIR/none" CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/c" bash "$HUD" --json
}

@test "hud-data: rca is null without a state file" {
  run _hud
  [ "$status" -eq 0 ]
  [ "$(jq -c .rca <<<"$output")" = null ]
}

@test "hud-data: rca object with the default grace, and rca_grace_minutes from stdin" {
  _line 20 reported 9 w.yml
  _line 300 done 8 w.yml
  run _hud
  [ "$(jq -r .rca.total <<<"$output")" = 2 ]
  [ "$(jq -r .rca.unhandled <<<"$output")" = 0 ]
  run _hud ',"rca_grace_minutes":10'
  [ "$(jq -r .rca.unhandled <<<"$output")" = 1 ]
  run _hud ',"rca_grace_minutes":"x"'
  [ "$(jq -r .rca.unhandled <<<"$output")" = 0 ]
}
