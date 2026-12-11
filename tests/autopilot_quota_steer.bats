#!/usr/bin/env bats
# Quota steering of the autopilot's effective max_dop (T20261124-140678). Temp state/config/cache files only.

load test_helper
SCRIPT="$REPO_ROOT/autopilot/scripts/autopilot-state.sh"

setup() {
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/state.json"
  export AUTOPILOT_CONFIG_FILE="$BATS_TEST_TMPDIR/config.json"
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export AUTOPILOT_TODAY="2026-10-28"
  export AUTOPILOT_NOW="2026-10-28T10:00:00Z"
  unset SLACK_WEBHOOK_URL SLACK_WEBHOOK_URL_DEV
  export AUTOPILOT_SLACK_SEND="$BATS_TEST_TMPDIR/no-such-sender.sh"
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  NOW=$(date -u -d "$AUTOPILOT_NOW" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$AUTOPILOT_NOW" +%s)
}

_ap() { bash "$SCRIPT" "$@"; }
# _cache <five_used> <five_secs_left> [<seven_used> <seven_secs_left>] [<written_secs_ago>]
_cache() {
  local ago="${5:-0}" seven=""
  [ -z "${3:-}" ] || seven=",\"seven_day\":{\"used_percentage\":$3,\"resets_at\":$(( NOW + $4 ))}"
  printf '{"version":1,"written_at":%s,"five_hour":{"used_percentage":%s,"resets_at":%s}%s}' \
    $(( NOW - ago )) "$1" $(( NOW + $2 )) "$seven" > "$CCXP_HUD_CACHE_DIR/rate-limits.json"
}
_on() { _ap config-set quota_steer 1 >/dev/null; }

@test "off by default: effective is the configured value and nothing else changes" {
  _cache 99 14000
  run _ap effective-dop; [ "$output" = 3 ]
  run _ap routine-free; [ "$output" = 1 ]
  run _ap slots --summary; [[ "$output" != *quota* ]]
  run _ap config-show --json; [ "$(jq -r .settings.quota_steer.value <<<"$output")" = 0 ]
  run _ap status; [ "$output" = off ]
}

@test "config: new keys validated, quota_steer 0 accepted, ranges enforced" {
  run _ap config-set quota_steer 2; [ "$status" -eq 2 ]
  run _ap config-set quota_low_pct 95; [ "$status" -eq 2 ]
  run _ap config-set quota_max_age_minutes 0; [ "$status" -eq 2 ]
  run _ap config-set quota_steer 0; [ "$status" -eq 0 ]
  run _ap config-set quota_low_pct 30; [ "$status" -eq 0 ]
}

@test "on, no cache file: no change" {
  _on
  run _ap effective-dop --json
  [ "$(jq -r .state <<<"$output")" = nodata ]; [ "$(jq -r .effective_max_dop <<<"$output")" = 3 ]
}

@test "on, stale cache: no change" {
  _on; _ap config-set max_dop 8 >/dev/null
  _cache 95 14000 "" "" 3600
  run _ap effective-dop; [ "$output" = 8 ]
}

@test "burn rate matters, not percent alone: 10% left a minute before reset is fine" {
  _on; _ap config-set max_dop 8 >/dev/null
  _cache 90 600
  run _ap effective-dop --json
  [ "$(jq -r .state <<<"$output")" = ok ]; [ "$(jq -r .effective_max_dop <<<"$output")" = 8 ]
}

@test "10% left with hours to go at this pace: floor = reserved + 1, routine dispatch paused" {
  _on; _ap config-set max_dop 8 >/dev/null
  _cache 90 14000
  run _ap effective-dop --json
  [ "$(jq -r .state <<<"$output")" = floor ]; [ "$(jq -r .effective_max_dop <<<"$output")" = 3 ]
  [ "$(jq -r .configured_max_dop <<<"$output")" = 8 ]; [ "$(jq -r .paused <<<"$output")" = true ]
  run _ap routine-free; [ "$output" = 0 ]
  run _ap slots --summary; [[ "$output" == *"quota floor"* ]]
  run _ap status --long; [[ "${lines[0]}" == off ]]
  [ "$(jq -r .max_dop "$AUTOPILOT_CONFIG_FILE")" = 8 ]   # configured value never rewritten
}

@test "floor follows reserved_slots" {
  _on; _ap config-set max_dop 8 >/dev/null; _ap config-set reserved_slots 4 >/dev/null
  _cache 90 14000
  run _ap effective-dop; [ "$output" = 5 ]
}

@test "moderately low and running out: reduced to half of max_dop, never under the floor" {
  _on; _ap config-set max_dop 8 >/dev/null
  _cache 70 9000   # 30% left, 9000 s to go after 9000 s elapsed: projects 140%
  run _ap effective-dop --json
  [ "$(jq -r .state <<<"$output")" = reduced ]; [ "$(jq -r .effective_max_dop <<<"$output")" = 4 ]
  run _ap routine-free; [ "$output" = 2 ]
}

@test "the tighter window wins (7d floor beats a healthy 5h)" {
  _on; _ap config-set max_dop 8 >/dev/null
  _cache 10 14000 95 500000
  run _ap effective-dop --json
  [ "$(jq -r .state <<<"$output")" = floor ]; [[ "$(jq -r .reason <<<"$output")" == seven_day* ]]
}

@test "quota_low_pct is configurable" {
  _on; _ap config-set max_dop 8 >/dev/null; _ap config-set quota_low_pct 40 >/dev/null
  _cache 70 14000   # 30% left, runs out: with low 40 this is the floor
  run _ap effective-dop; [ "$output" = 3 ]
}

@test "report and status --long show the steering line only while on" {
  _ap start >/dev/null
  run _ap report; [[ "$output" != *"quota steer"* ]]
  _on; _cache 90 14000
  run _ap report; [[ "$output" == *"quota steer: floor"* ]]
  run _ap status --long; [ "${lines[0]}" = on ]; [[ "${lines[1]}" == *"quota steer: floor"* ]]
  run _ap status; [ "$output" = on ]
}

@test "reduced that would not lower anything (max_dop at the floor) reads as ok" {
  _on
  _cache 70 9000
  run _ap effective-dop --json; [ "$(jq -r .state <<<"$output")" = ok ]
}
