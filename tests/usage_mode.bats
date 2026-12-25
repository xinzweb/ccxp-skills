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

@test "DAY 40%/h: AMBER as soon as the marker leaves the end (after the 15 min guard), RED from 1:15" {
  run day 40 1800 --explain; [ "${lines[0]}" = AMBER ]; [[ "${lines[2]}" == *"marker cell 5"* ]]; [[ "${lines[2]}" == *"fill 2 "* ]]
  [ "$(day 40 0)" = GREEN ]
  [ "$(day 40 2700)" = AMBER ]
  [ "$(day 40 3600)" = AMBER ]
  [ "$(day 40 4500)" = RED ]
  [ "$(day 40 5400)" = RED ]
  run day 40 5400 --explain; [[ "${lines[2]}" == *"runs out in 1h"* ]]   # runout 2:30, now 1:30
}

@test "DAY 25%/h: runs out at 4:00 (cell 8): AMBER from the start of the burn, RED from 80% (3:12), not 5% earlier" {
  run day 25 7200 --explain; [[ "${lines[2]}" == *"marker cell 8"* ]]
  [ "$(day 25 1800)" = AMBER ]     # 0:30, fill 1.25: low fill, marker off the end
  [ "$(day 25 9600)" = AMBER ]     # 2:40, 66.7%
  [ "$(day 25 10500)" = AMBER ]    # 2:55, 72.9%
  [ "$(day 25 10800)" = AMBER ]    # 3:00, 75%: RED before d100000224
  [ "$(day 25 11400)" = AMBER ]    # 3:10, 79.2%
  [ "$(day 25 11520)" = RED ]      # 3:12, 80%: the fill meets the marker
}

@test "DAY 22%/h: runs out at 4:33 (cell 9): AMBER, RED from about 4:08" {
  run day 22 7200 --explain; [[ "${lines[2]}" == *"marker cell 9"* ]]
  [ "$(day 22 12600)" = AMBER ]    # 3:30, 77%
  [ "$(day 22 14700)" = AMBER ]    # 4:05, 89.8%
  [ "$(day 22 15000)" = RED ]      # 4:10, 91.7%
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

@test "WEEK: a steady burn that runs out at half the window: cell 5, AMBER from the start, RED at fill 5 (16.8 h cells)" {
  run week 1.190476 100800 --explain; [[ "${lines[3]}" == *"marker cell 5"* ]]   # 100% in 84 h
  [ "$(week 1.190476 100800)" = AMBER ]   # 28 h, 33%
  [ "$(week 1.190476 121000)" = AMBER ]   # 33.6 h, 40%
  [ "$(week 1.190476 151200)" = RED ]     # 42 h, 50%
}

@test "WEEK: a 0.55%/h burn (runs out after the reset) never leaves GREEN; a 5% blip uses the 16.8 h floor and stays on cell 10" {
  [ "$(week 0.55 349000)" = GREEN ]
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/wblip"
  play seven_day 604800 "0:0" "3600:5"
  run bash -c "HUD_RATE_NOW=$((S + 3600)) bash '$UM' --explain --no-write"
  [ "${lines[1]}" = "DOP unlimited" ]; [[ "${lines[3]}" == *"marker cell 10"* ]]
}

@test "--explain prints the DOP of the mode: GREEN unlimited, AMBER 1, RED 0" {
  run day 10 2700 --explain; [ "${lines[1]}" = "DOP unlimited" ]
  run day 40 3600 --explain; [ "${lines[0]}" = AMBER ]; [ "${lines[1]}" = "DOP 1" ]
  run day 40 4500 --explain; [ "${lines[0]}" = RED ]; [ "${lines[1]}" = "DOP 0" ]
}

@test "new rule: marker at the end is GREEN, marker off the end with low fill is AMBER" {
  run day 10 7200 --explain; [ "${lines[0]}" = GREEN ]; [[ "${lines[2]}" == *"marker cell 10"* ]]
  run day 30 3600 --explain; [ "${lines[0]}" = AMBER ]; [[ "${lines[2]}" == *"marker cell 7"* ]]; [[ "${lines[2]}" == *"fill 3 "* ]]   # f 3 is far below p 6.7
}

@test "AMBER whenever the run-out comes before the reset, even when the marker is drawn on the last cell (T20261220-896827)" {
  # live case: WEEK, reset in 126 h, runs out in 119.9 h: p 9.64 draws on cell 10, but the mode must be AMBER
  run week 0.6176 151200 --explain
  [ "${lines[0]}" = AMBER ]
  [[ "${lines[3]}" == *"marker cell 10"* ]]; [[ "${lines[3]}" == *"runs out in 119.9h"* ]]; [[ "${lines[3]}" == *"AMBER"* ]]
  run week 0.6176 151200 --json
  [ "$(jq -r '.windows[1].p < 9.65 and .windows[1].p > 9.6 and .windows[1].cell == 10' <<<"$output")" = true ]
  [ "$(day 20.5 3600)" = AMBER ]          # runs out at 4:53 of 5:00 (p 9.76)
  [ "$(day 20.1 3600)" = AMBER ]          # 4:58, still before the reset
}

@test "the hold clock only runs while no run-out before the reset is projected (a run-out in the last half cell still clears it)" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/holdband"
  play five_hour 18000 "0:0" "1800:10.25" "3600:20.5"   # 20.5%/h: runs out at 4:53, p 9.76 (drawn on cell 10)
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = AMBER ]
  [ "$(jq -r '.DAY.clear' "$CCXP_HUD_CACHE_DIR/usage-mode.json")" = null ]
  play five_hour 18000 "9000:21"                          # calm: no run-out any more, the hold starts
  [ "$(HUD_RATE_NOW=$((S + 9000)) bash "$UM")" = AMBER ]
  [ "$(jq -r '.DAY.clear' "$CCXP_HUD_CACHE_DIR/usage-mode.json")" = $((S + 9000)) ]
}

@test "a run-out exactly at the reset, or after it, is GREEN (runout_h absent)" {
  [ "$(day 20 3600)" = GREEN ]            # 100% at exactly 5:00 = the reset
  run day 20 3600 --json; [ "$(jq -r '.windows[0].runout_h' <<<"$output")" = null ]
  [ "$(jq -r '.windows[0].p' <<<"$output")" = 10 ]
  [ "$(day 19.9 3600)" = GREEN ]          # 5:01, after the reset
  [ "$(day 19 3600)" = GREEN ]
}

@test "early-window guard: no AMBER in the first 15 minutes, AMBER from 15 minutes; RED applies at once" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/warm0"
  play five_hour 18000 "0:0" "600:10"
  [ "$(HUD_RATE_NOW=$((S + 600)) bash "$UM" --no-write)" = GREEN ]   # run-out before the reset, but the window is 10 min old
  run bash -c "HUD_RATE_NOW=$((S + 600)) bash '$UM' --explain --no-write"; [[ "${lines[2]}" != *"marker cell 10"* ]]
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/warm"
  play five_hour 18000 "0:0" "600:10" "900:15"
  [ "$(HUD_RATE_NOW=$((S + 900)) bash "$UM" --no-write)" = AMBER ]
  [ "$(USAGE_MODE_WARMUP=1200 HUD_RATE_NOW=$((S + 900)) bash "$UM" --no-write)" = GREEN ]   # env override
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/warm-red"
  play five_hour 18000 "0:0" "600:60"
  [ "$(HUD_RATE_NOW=$((S + 600)) bash "$UM" --no-write)" = RED ]
}

@test "hysteresis on the way back: AMBER holds until the marker has stayed at the end for the hold time" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hold"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = AMBER ]
  play five_hour 18000 "9000:41"          # calm: no run-out before the reset any more
  [ "$(HUD_RATE_NOW=$((S + 9000)) bash "$UM")" = AMBER ]    # first sight at the end: the hold starts
  [ "$(HUD_RATE_NOW=$((S + 9300)) bash "$UM")" = AMBER ]    # 300 s of 600
  [ "$(HUD_RATE_NOW=$((S + 9700)) bash "$UM")" = GREEN ]    # 700 s
  # the hold is env-overridable
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hold2"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  HUD_RATE_NOW=$((S + 3600)) bash "$UM" >/dev/null
  play five_hour 18000 "9000:41"
  [ "$(USAGE_MODE_HOLD=0 HUD_RATE_NOW=$((S + 9000)) bash "$UM")" = GREEN ]
}

@test "hysteresis on the way back: the hold restarts when the marker leaves the end again" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hold3"
  play five_hour 18000 "0:0" "1800:20" "3600:40"
  HUD_RATE_NOW=$((S + 3600)) bash "$UM" >/dev/null
  play five_hour 18000 "9000:41"
  [ "$(HUD_RATE_NOW=$((S + 9000)) bash "$UM")" = AMBER ]
  play five_hour 18000 "9300:85"          # a new burst: marker off the end, the clock is cleared
  [ "$(HUD_RATE_NOW=$((S + 9300)) bash "$UM")" = RED ]
  [ "$(jq -r '.DAY.clear' "$CCXP_HUD_CACHE_DIR/usage-mode.json")" = null ]
}

@test "--display adds the traffic-light dot; the default output stays the bare word" {
  run day 10 7200 --display; [ "$output" = "🟢 GREEN" ]
  run day 30 3600 --display; [ "$output" = "🟡 AMBER" ]
  run day 40 4500 --display; [ "$output" = "🔴 RED" ]
  run day 30 3600; [ "$output" = AMBER ]
}

@test "hysteresis: a window that was RED stays RED inside the 0.2 cell margin, and without that history it is AMBER" {
  # 56.2% at 1:30 after 40% at 1:00: fill 5.62 sits 0.08 cell below the marker (p 5.70): inside the 0.2 cell margin
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hyst"
  play five_hour 18000 "0:0" "1800:20" "3600:40" "4500:50"
  [ "$(HUD_RATE_NOW=$((S + 4500)) bash "$UM")" = RED ]       # writes the state
  play five_hour 18000 "5400:56.2"
  [ "$(HUD_RATE_NOW=$((S + 5400)) bash "$UM" --no-write)" = RED ]
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/fresh"        # same readings, never seen RED
  play five_hour 18000 "0:0" "1800:20" "3600:40" "5400:56.2"
  [ "$(HUD_RATE_NOW=$((S + 5400)) bash "$UM" --no-write)" = AMBER ]
}

@test "a slow window is never RED before it is used up: 95, 97 and 99% are GREEN, 100% is RED (d100000224)" {
  local u
  for u in 95 97 99; do
    export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/slow-$u"
    play seven_day 604800 "0:0" "302400:$u" "576000:$u.1"   # 0.1% in 76 h: no run-out before the reset, 8 h left
    run bash -c "HUD_RATE_NOW=$((S + 576000)) bash '$UM' --explain --no-write"
    [ "${lines[0]}" = GREEN ]; [ "${lines[1]}" = "DOP unlimited" ]; [[ "${lines[3]}" == *"marker cell 10"* ]]
  done
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/slow-100"
  play seven_day 604800 "0:0" "302400:99" "576000:100"
  [ "$(HUD_RATE_NOW=$((S + 576000)) bash "$UM" --no-write)" = RED ]
}

@test "a window that was RED leaves RED once no run-out is projected, however full it is (d100000224)" {
  # the case of 2026-12-25: a fast evening made WEEK RED, then 93% (here 99%) at a crawl stayed RED up to the reset
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/stuck"
  play seven_day 604800 "0:0" "302400:50" "363600:98.9"
  [ "$(HUD_RATE_NOW=$((S + 363600)) bash "$UM")" = RED ]
  play seven_day 604800 "576000:99"
  [ "$(HUD_RATE_NOW=$((S + 576000)) bash "$UM")" = AMBER ]   # the 10 min hold
  [ "$(HUD_RATE_NOW=$((S + 576700)) bash "$UM")" = GREEN ]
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
  play five_hour 18000 "9000:41"   # calm again: no run-out; the stale state would hold AMBER, the fresh one does not
  [ "$(HUD_RATE_NOW=$((S + 9000)) bash "$UM" --no-write)" = GREEN ]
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
