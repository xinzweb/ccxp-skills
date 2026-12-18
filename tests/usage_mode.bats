#!/usr/bin/env bats
# Tests for agent-pairing/scripts/usage-mode.sh: the GREEN|AMBER|RED throttling mode (T20261217-333788). The worked examples
# of the spec are the fixtures: a window is replayed minute by minute through hud-rate-cache.sh write, then read back.

load test_helper
UM="$REPO_ROOT/agent-pairing/scripts/usage-mode.sh"
RC="$REPO_ROOT/hud/scripts/hud-rate-cache.sh"
S=1800000000   # window start, on a 900 s and a 3600 s slot boundary

setup() {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
}

# play KEY WINDOW_SEC STEP_SEC "t:used t:used ..."  (t in seconds from the window start): write each reading at its time
play() {
  local key="$1" wsec="$2" pair
  shift 2
  for pair in "$@"; do
    HUD_RATE_NOW=$((S + ${pair%%:*})) bash "$RC" write <<<"{\"$key\":{\"used_percentage\":${pair##*:},\"resets_at\":$((S + wsec))}}"
  done
}

# sim KEY WINDOW_SEC RATE_PCT_PER_HOUR AT_SEC [--explain]: replay a steady burn up to AT_SEC in a fresh cache (the cache keeps the
# newest reading, so each moment is its own replay), then print the mode (or the explanation) at that moment
sim() {
  local key="$1" wsec="$2" rate="$3" at="$4" flag="${5:-}" t step=300 pairs=()
  [ "$wsec" -gt 18000 ] && step=3600
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/c-$key-$rate-$at"
  for ((t = 0; t <= at; t += step)); do pairs+=("$t:$(awk -v r="$rate" -v t="$t" 'BEGIN{printf "%.4f", r*t/3600}')"); done
  [ "$((at % step))" -eq 0 ] || pairs+=("$at:$(awk -v r="$rate" -v t="$at" 'BEGIN{printf "%.4f", r*t/3600}')")
  play "$key" "$wsec" "${pairs[@]}"
  HUD_RATE_NOW=$((S + at)) bash "$UM" --no-write $flag
}
day() { sim five_hour 18000 "$@"; }
week() { sim seven_day 604800 "$@"; }

@test "no data at all: GREEN (fail open), exit 0" {
  run bash "$UM" --no-write
  [ "$status" -eq 0 ]; [ "$output" = GREEN ]
}

@test "bad option is exit 64" {
  run bash "$UM" --bogus
  [ "$status" -eq 64 ]
}

@test "DAY 40%/h: 0:30 GREEN with the marker on cell 5, 0:45 GREEN, 1:00 AMBER, 1:15 RED, 1:30 RED" {
  run day 40 1800 --explain; [ "${lines[0]}" = GREEN ]; [[ "${lines[2]}" == *"marker cell 5"* ]]; [[ "${lines[2]}" == *"fill 2 "* ]]
  [ "$(day 40 0)" = GREEN ]
  [ "$(day 40 2700)" = GREEN ]
  [ "$(day 40 3600)" = AMBER ]
  [ "$(day 40 4500)" = RED ]
  [ "$(day 40 5400)" = RED ]
  run day 40 5400 --explain; [[ "${lines[2]}" == *"runs out in 1h"* ]]   # runout 2:30, now 1:30
}

@test "DAY 25%/h: runs out at 4:00 (cell 8); AMBER from 70% (2:48), RED from 75% (3:00)" {
  run day 25 7200 --explain; [[ "${lines[2]}" == *"marker cell 8"* ]]
  [ "$(day 25 9600)" = GREEN ]     # 2:40, 66.7%
  [ "$(day 25 10200)" = AMBER ]    # 2:50, 70.8%
  [ "$(day 25 10500)" = AMBER ]    # 2:55, 72.9%
  [ "$(day 25 10800)" = RED ]      # 3:00, 75%
}

@test "DAY 22%/h: runs out at 4:33 (cell 9); AMBER from about 3:38, RED from about 4:00" {
  run day 22 7200 --explain; [[ "${lines[2]}" == *"marker cell 9"* ]]
  [ "$(day 22 12600)" = GREEN ]    # 3:30, 77%
  [ "$(day 22 13500)" = AMBER ]    # 3:45, 82.5% (edge at 80.9%, 3:41)
  [ "$(day 22 14700)" = RED ]      # 4:05, 89.9%
}

@test "DAY 10%/h: the marker stays on cell 10 and the mode is always GREEN" {
  run day 10 7200 --explain; [[ "${lines[2]}" == *"marker cell 10"* ]]
  [ "$(day 10 3600)" = GREEN ]
  [ "$(day 10 14400)" = GREEN ]
  [ "$(day 10 17400)" = GREEN ]
}

@test "blip: 5% in the first 2 minutes counts as 10%/h over the one-cell floor: GREEN, marker on cell 10" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/blip"
  play five_hour 18000 "0:0" "120:5"
  run bash -c "HUD_RATE_NOW=$((S + 120)) bash '$UM' --explain --no-write"
  [ "${lines[0]}" = GREEN ]; [[ "${lines[2]}" == *"rate 10%/h"* ]]; [[ "${lines[2]}" == *"marker cell 10"* ]]
}

@test "burst then calm: the marker moves right and the mode steps down" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/burst"
  play five_hour 18000 "0:0" "900:20" "1800:40"
  [ "$(HUD_RATE_NOW=$((S + 1800)) bash "$UM" --no-write)" = RED ]   # 80%/h
  play five_hour 18000 "2700:40" "3600:40" "5400:40"
  run bash -c "HUD_RATE_NOW=$((S + 5400)) bash '$UM' --explain --no-write"
  [ "${lines[0]}" = GREEN ]; [[ "${lines[2]}" == *"rate 0%/h"* ]]; [[ "${lines[2]}" == *"marker cell 10"* ]]
}

@test "WEEK: a steady burn that runs out at half the window: cell 5, AMBER at fill 4, RED at fill 5 (16.8 h cells)" {
  run week 1.190476 100800 --explain; [[ "${lines[3]}" == *"marker cell 5"* ]]   # 100% in 84 h
  [ "$(week 1.190476 100800)" = GREEN ]   # 28 h, 33%
  [ "$(week 1.190476 121000)" = AMBER ]   # 33.6 h, 40%
  [ "$(week 1.190476 151200)" = RED ]     # 42 h, 50%
}

@test "WEEK: a 0.6%/h burn never leaves GREEN; a 5% blip uses the 16.8 h floor and stays on cell 10" {
  [ "$(week 0.595238 349000)" = GREEN ]
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/wblip"
  play seven_day 604800 "0:0" "3600:5"
  run bash -c "HUD_RATE_NOW=$((S + 3600)) bash '$UM' --explain --no-write"
  [ "${lines[1]}" = "DOP unlimited" ]; [[ "${lines[3]}" == *"marker cell 10"* ]]
}

@test "--explain prints the DOP of the mode: GREEN unlimited, AMBER 2, RED 1" {
  run day 40 2700 --explain; [ "${lines[1]}" = "DOP unlimited" ]
  run day 40 3600 --explain; [ "${lines[0]}" = AMBER ]; [ "${lines[1]}" = "DOP 2" ]
  run day 40 4500 --explain; [ "${lines[0]}" = RED ]; [ "${lines[1]}" = "DOP 1" ]
}

@test "hysteresis: a window that was RED stays RED inside the 0.2 cell margin, and without that history it is AMBER" {
  # 54.8% at 1:30 after 40% at 1:00: fill 5.48 sits 0.57 cell below the marker (5.48 > p - 0.7 but < p - 0.5)
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hyst"
  play five_hour 18000 "0:0" "1800:20" "3600:40" "4500:50"
  [ "$(HUD_RATE_NOW=$((S + 4500)) bash "$UM")" = RED ]       # writes the state
  play five_hour 18000 "5400:54.8"
  [ "$(HUD_RATE_NOW=$((S + 5400)) bash "$UM" --no-write)" = RED ]
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/fresh"        # same readings, never seen RED
  play five_hour 18000 "0:0" "1800:20" "3600:40" "5400:54.8"
  [ "$(HUD_RATE_NOW=$((S + 5400)) bash "$UM" --no-write)" = AMBER ]
}

@test "hysteresis: a window that was AMBER stays AMBER inside the margin, then steps down to GREEN past it" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hyst2"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = AMBER ]
  play five_hour 18000 "3900:42"
  run bash -c "HUD_RATE_NOW=$((S + 3900)) bash '$UM' --explain --no-write"
  [ "${lines[0]}" = AMBER ]
  play five_hour 18000 "9000:41"
  [ "$(HUD_RATE_NOW=$((S + 9000)) bash "$UM" --no-write)" = GREEN ]
}

@test "a corrupt state file does not disable the mode (fail open on the state, not on the data)" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/corrupt"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  printf '{"DAY":"x"}' >"$CCXP_HUD_CACHE_DIR/usage-mode.json"
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = AMBER ]
}

@test "mode is the worst of DAY and WEEK; --no-write leaves no state; state of another reset time is ignored" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/both"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  play seven_day 604800 "0:0" "3600:1"
  HUD_RATE_NOW=$((S + 3600)) bash "$UM" --no-write >/dev/null
  [ ! -e "$CCXP_HUD_CACHE_DIR/usage-mode.json" ]
  run bash -c "HUD_RATE_NOW=$((S + 3600)) bash '$UM' --json"
  [ "$(jq -r '.mode' <<<"$output")" = AMBER ]
  [ "$(jq -r '[.windows[] | select(.label == "WEEK") | .colour][0]' <<<"$output")" = GREEN ]
  # the saved AMBER belongs to this reset time: a window reset a day later starts fresh
  jq '.DAY.resets += 86400' "$CCXP_HUD_CACHE_DIR/usage-mode.json" >"$BATS_TEST_TMPDIR/st" && cp "$BATS_TEST_TMPDIR/st" "$CCXP_HUD_CACHE_DIR/usage-mode.json"
  play five_hour 18000 "3900:42"
  [ "$(HUD_RATE_NOW=$((S + 3900)) bash "$UM" --no-write)" = GREEN ]
}

@test "runout_h is absent when the projection is at or past the window end" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/runout"
  play five_hour 18000 "0:0" "3600:10"   # 10%/h: runs out at 10 h, past the 5 h window
  run bash -c "HUD_RATE_NOW=$((S + 3600)) bash '$UM' --json --no-write"
  [ "$(jq -r '.windows[0] | has("runout_h") and (.runout_h != null)' <<<"$output")" = false ]
  play five_hour 18000 "7200:60"         # 30%/h-ish burst: runs out well before the end
  run bash -c "HUD_RATE_NOW=$((S + 7200)) bash '$UM' --json --no-write"
  [ "$(jq -r '.windows[0].runout_h != null' <<<"$output")" = true ]
}
