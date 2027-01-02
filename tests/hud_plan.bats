#!/usr/bin/env bats
# Tests for hud/scripts/hud-plan.sh, the one reader of the plan name in the profile's .claude.json, and for what
# agent-pairing/scripts/usage-mode.sh says about DAY on a plan without a five-hour limit (T20270101-343739).
# Every value of the fixtures is made up.

load test_helper
HP="$REPO_ROOT/hud/scripts/hud-plan.sh"
UM="$REPO_ROOT/agent-pairing/scripts/usage-mode.sh"
RC="$REPO_ROOT/hud/scripts/hud-rate-cache.sh"
NOW=1800000000

setup() {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export HUD_RATE_NOW="$NOW"
  export TZ=UTC
  CONF="$CLAUDE_CONFIG_DIR/.claude.json"
}

# account PLAN [FILE]: a profile config with an account of that plan beside made-up fields that must never be repeated
account() {
  printf '{"userID":"fake-user-id","oauthAccount":{"accountUuid":"fake-uuid","emailAddress":"person@example.com","displayName":"Fake Person","organizationRateLimitTier":"fake_tier","planDisplayName":"%s"}}\n' "$1" >"${2:-$CONF}"
}

# week USED [RESET_IN_SEC]: a live weekly reading in the rate cache, no five-hour one
week() {
  bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":$1,\"resets_at\":$((NOW + ${2:-302400}))}}"
}

day_json() { bash "$UM" --json --no-write | jq -c '.windows[0]'; }

# ---- the helper ----

@test "plan: prints the plan name of the profile's .claude.json and nothing else of the account" {
  account Ultra
  run bash "$HP"
  [ "$status" -eq 0 ]
  [ "$output" = Ultra ]
  run cat "$CCXP_HUD_CACHE_DIR/plan-name"
  [[ "$output" == *Ultra* ]]
  [[ "$output" != *fake* && "$output" != *example.com* && "$output" != *"Fake Person"* ]]
}

@test "plan: without CLAUDE_CONFIG_DIR the default profile's file is \$HOME/.claude.json" {
  account Ultra "$HOME/.claude.json"
  account Other
  run env -u CLAUDE_CONFIG_DIR bash "$HP"
  [ "$status" -eq 0 ]
  [ "$output" = Ultra ]
}

@test "plan: no file, a broken file, no account, no field or a field that is no plain name: nothing, exit 0" {
  run bash "$HP"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  local body
  for body in 'not json {' '[]' '{}' '{"oauthAccount":null}' '{"oauthAccount":"x"}' '{"oauthAccount":{}}' \
    '{"oauthAccount":{"planDisplayName":7}}' '{"oauthAccount":{"planDisplayName":["Ultra"]}}' \
    '{"oauthAccount":{"planDisplayName":"Ultra\nMax"}}' '{"oauthAccount":{"planDisplayName":"a-name-that-is-far-too-long-to-be-the-name-of-any-plan"}}'; do
    rm -f "$CCXP_HUD_CACHE_DIR/plan-name"
    printf '%s\n' "$body" >"$CONF"
    run bash "$HP"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "for $body: $status $output"; false; }
  done
}

@test "plan: the file is read again only when its change time or size moved" {
  account Ultra
  touch -t 202701010000 "$CONF"
  [ "$(bash "$HP")" = Ultra ]
  account Maxed   # same size
  touch -t 202701010000 "$CONF"
  [ "$(bash "$HP")" = Ultra ]
  touch -t 202701010001 "$CONF"
  [ "$(bash "$HP")" = Maxed ]
}

@test "plan: a file that cannot be parsed is not remembered" {
  printf '{"oauthAccount":{"planDisplayName":"Ultra"}' >"$CONF"
  touch -t 202701010000 "$CONF"
  [ -z "$(bash "$HP")" ]
  [ ! -e "$CCXP_HUD_CACHE_DIR/plan-name" ]
}

@test "plan: no cache dir to write still prints the name" {
  account Ultra
  : >"$BATS_TEST_TMPDIR/plain-file"
  run env CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/plain-file/cache" bash "$HP"
  [ "$status" -eq 0 ]
  [ "$output" = Ultra ]
}

# ---- usage-mode.sh ----

@test "usage mode: Ultra with a weekly reading and no five-hour window: DAY has no limit on this plan" {
  account Ultra
  week 20
  run bash "$UM" --explain --no-write
  [ "$status" -eq 0 ]
  [ "${lines[2]}" = "DAY: no limit on this plan, GREEN" ]
  run day_json
  [ "$(jq -r '"\(.label) \(.known) \(.unlimited) \(.used)"' <<<"$output")" = "DAY false true null" ]
}

@test "usage mode: another plan, no plan or no file: DAY is unknown, as before" {
  week 20
  local plan
  for plan in "" Max Pro ultra "Ultra Lite"; do
    if [ -n "$plan" ]; then account "$plan"; fi
    run bash "$UM" --explain --no-write
    [ "${lines[2]}" = "DAY: -- unknown, no live window, GREEN" ] || { echo "for $plan: ${lines[2]}"; false; }
    [ "$(day_json | jq 'has("unlimited")')" = false ]
    rm -f "$CCXP_HUD_CACHE_DIR/plan-name"
  done
}

@test "usage mode: Ultra with a live five-hour window shows the window, not unlimited" {
  account Ultra
  bash "$RC" write <<<"{\"five_hour\":{\"used_percentage\":30,\"resets_at\":$((NOW + 9000))},\"seven_day\":{\"used_percentage\":20,\"resets_at\":$((NOW + 302400))}}"
  run day_json
  [ "$(jq -r '"\(.known) \(.used) \(has("unlimited"))"' <<<"$output")" = "true 30 false" ]
}

@test "usage mode: an expired five-hour reading in the cache and the log does not bring DAY back" {
  account Ultra
  HUD_RATE_NOW=$((NOW - 20000)) bash "$RC" write <<<"{\"five_hour\":{\"used_percentage\":88,\"resets_at\":$((NOW - 5000))}}"
  week 20
  run bash "$UM" --explain --no-write
  [ "${lines[2]}" = "DAY: no limit on this plan, GREEN" ]
}

@test "usage mode: Ultra without a live weekly reading claims nothing about DAY" {
  account Ultra
  run day_json
  [ "$(jq -r 'has("unlimited")' <<<"$output")" = false ]
  HUD_RATE_NOW=$((NOW - 20000)) bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":50,\"resets_at\":$((NOW - 5000))}}"
  run day_json
  [ "$(jq -r 'has("unlimited")' <<<"$output")" = false ]
}

@test "usage mode: the plan changes no mode, whatever WEEK says and whatever DAY colour was kept" {
  local used kept want got out plan
  for used in 0 20 60 100; do
    for kept in "" AMBER RED; do
      want=""
      for plan in Max Ultra; do
        export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/m-$used-$kept-$plan"
        account "$plan"
        week "$used"
        if [ -n "$kept" ]; then printf '{"DAY":{"colour":"%s","resets":%s}}' "$kept" $((NOW + 600)) >"$CCXP_HUD_CACHE_DIR/usage-mode.json"; fi
        out=$(bash "$UM" --json --no-write)
        got="$(jq -c '[.mode, [.windows[].colour]]' <<<"$out") $(bash "$UM" --no-write)"
        if [ "$plan" = Max ]; then want="$got"; fi
      done
      [ "$got" = "$want" ] || { echo "used $used kept $kept: $want, on Ultra $got"; false; }
      [ "$(jq -r '.windows[0].unlimited' <<<"$out")" = true ]
    done
  done
}

@test "usage mode: the bare word does not read the account file at all" {
  account Ultra
  week 20
  run bash "$UM" --no-write
  [ "$output" = GREEN ]
  run bash "$UM" --display --no-write
  [ ! -e "$CCXP_HUD_CACHE_DIR/plan-name" ]
}
