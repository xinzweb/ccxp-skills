#!/usr/bin/env bats
# Tests for the snapshot log of hud/scripts/hud-rate-cache.sh: one 5-hour usage sample per 15-minute slot, behind the HUD
# usage strip (T20261214-795038). The latest-snapshot contract of `write|read|path` stays in tests/hud_rate_cache.bats.

load test_helper
RC="$REPO_ROOT/hud/scripts/hud-rate-cache.sh"

setup() {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export HUD_RATE_NOW=1800000000   # exactly on a 900 s slot boundary
  H="$CCXP_HUD_CACHE_DIR/rate-history.jsonl"
}

# win USED RESETS -> the stdin of `write` for the five-hour window
win() { printf '{"five_hour":{"used_percentage":%s,"resets_at":%s}}' "$1" "$2"; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

@test "write: one sample line per slot (slot start, used, reset), mode 600" {
  run bash -c "$(declare -f win); win 23.5 1800004000 | bash '$RC' write"
  [ "$status" -eq 0 ]
  [ "$(cat "$H")" = '{"t":1800000000,"u":23.5,"r":1800004000}' ]
  [ "$(mode "$H")" = 600 ]
}

@test "write: the slot start is floored, and two writes in one slot keep the first" {
  export HUD_RATE_NOW=1800000100
  win 10 1800004000 | bash "$RC" write
  export HUD_RATE_NOW=1800000899
  win 55 1800004000 | bash "$RC" write
  [ "$(wc -l < "$H" | tr -d ' ')" = 1 ]
  [ "$(cat "$H")" = '{"t":1800000000,"u":10,"r":1800004000}' ]
}

@test "write: the next slot adds a second line" {
  win 10 1800004000 | bash "$RC" write
  export HUD_RATE_NOW=1800000900
  win 12 1800004000 | bash "$RC" write
  run jq -c '[.t, .u]' "$H"
  [ "${lines[0]}" = '[1800000000,10]' ]
  [ "${lines[1]}" = '[1800000900,12]' ]
}

@test "write: no five-hour window or no reset time adds no sample; the snapshot file is still written" {
  run bash -c "printf '%s' '{\"seven_day\":{\"used_percentage\":10,\"resets_at\":1800300000}}' | bash '$RC' write"
  [ "$status" -eq 0 ]
  [ ! -e "$H" ]
  run bash -c "printf '%s' '{\"five_hour\":{\"used_percentage\":10}}' | bash '$RC' write"
  [ "$status" -eq 0 ]
  [ ! -e "$H" ]
  [ -f "$CCXP_HUD_CACHE_DIR/rate-limits.json" ]
}

@test "write: retention prunes samples older than 3 days on write, keeps recent ones" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  old=$(( 1800000000 - 3 * 86400 - 900 ))
  keep=$(( 1800000000 - 3 * 86400 + 900 ))
  printf '{"t":%s,"u":5,"r":1799990000}\n{"t":%s,"u":6,"r":1799990000}\n' "$old" "$keep" > "$H"
  win 20 1800004000 | bash "$RC" write
  run jq -r '.t' "$H"
  [ "${lines[0]}" = "$keep" ]
  [ "${lines[1]}" = 1800000000 ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "write: the size cap drops the oldest lines first and keeps the new sample" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  # ~3000 recent lines of ~45 bytes: well over 64 KiB
  start=$(( 1800000000 - 86400 ))
  awk -v s="$start" 'BEGIN { for (i = 0; i < 3000; i++) printf "{\"t\":%d,\"u\":%d,\"r\":1799990000}\n", s + i, i % 100 }' > "$H"
  win 20 1800004000 | bash "$RC" write
  size=$(wc -c < "$H" | tr -d ' ')
  [ "$size" -le 65536 ]
  [ "$(tail -n 1 "$H")" = '{"t":1800000000,"u":20,"r":1800004000}' ]
  # the oldest went first: the first remaining line is later than the very first one
  first=$(head -n 1 "$H" | jq -r .t)
  [ "$first" -gt "$start" ]
  # still whole lines
  run jq -e . "$H"
  [ "$status" -eq 0 ]
}

@test "write: a held lock skips the sample without waiting; the snapshot file is still written" {
  mkdir -p "$CCXP_HUD_CACHE_DIR/rate-history.lock"
  run timeout 5 bash -c "$(declare -f win); win 23.5 1800004000 | bash '$RC' write"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$H" ]
  [ -f "$CCXP_HUD_CACHE_DIR/rate-limits.json" ]
  [ -d "$CCXP_HUD_CACHE_DIR/rate-history.lock" ]   # someone else's lock is left alone
}

@test "write: the lock is released after a sample" {
  win 23.5 1800004000 | bash "$RC" write
  [ ! -d "$CCXP_HUD_CACHE_DIR/rate-history.lock" ]
}

@test "write: an unwritable cache dir exits 0 silently" {
  export CCXP_HUD_CACHE_DIR=/dev/null/nope
  run bash -c "$(declare -f win); win 23.5 1800004000 | bash '$RC' write"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "write: no jq exits 0 silently and writes nothing" {
  nojq="$BATS_TEST_TMPDIR/nojq"
  mkdir -p "$nojq"
  for c in date mkdir mktemp chmod mv rm cat find wc tail head sed tr dirname stat awk grep; do
    p=$(command -v "$c") && ln -sf "$p" "$nojq/$c"
  done
  run env PATH="$nojq" "$BASH" -c "printf '%s' '{\"five_hour\":{\"used_percentage\":1,\"resets_at\":1800004000}}' | '$BASH' '$RC' write"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$H" ]
}

@test "history: prints the samples of the live window (reset time within 60 s), oldest first, as JSON" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  cat > "$H" <<'EOF'
{"t":1799999100,"u":30,"r":1800004030}
{"t":1799998200,"u":20,"r":1800004000}
{"t":1799990000,"u":90,"r":1799985000}
{"t":1799999990,"u":50,"r":1800009000}
EOF
  run bash "$RC" history 1800004000
  [ "$status" -eq 0 ]
  [ "$output" = '[{"t":1799998200,"u":20},{"t":1799999100,"u":30}]' ]
}

@test "history: an unknown window, a missing file and an empty log print nothing and exit 0" {
  run bash "$RC" history 1800004000
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  printf '{"t":1799998200,"u":20,"r":1800004000}\n' > "$H"
  run bash "$RC" history 1800099999
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  : > "$H"
  run bash "$RC" history 1800004000
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "history: a corrupt line is skipped, a bad argument is a usage error" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  printf 'not json\n{"t":1799998200,"u":20,"r":1800004000}\n' > "$H"
  run bash "$RC" history 1800004000
  [ "$output" = '[{"t":1799998200,"u":20}]' ]
  run bash "$RC" history
  [ "$status" -eq 64 ]
  run bash "$RC" history soon
  [ "$status" -eq 64 ]
}

@test "write: a new window's first sample is kept when the old window's sample is in the same slot" {
  HUD_RATE_NOW=1800000100 bash -c "$(declare -f win); win 95 1800000500 | bash '$RC' write"
  HUD_RATE_NOW=1800000600 bash -c "$(declare -f win); win 1 1800018500 | bash '$RC' write"
  run bash "$RC" history 1800018500
  [ "$output" = '[{"t":1800000000,"u":1}]' ]
  run bash "$RC" history 1800000500
  [ "$output" = '[{"t":1800000000,"u":95}]' ]
}

@test "write: a snapshot with only the weekly window logs no five-hour sample (the old window is not a live reading)" {
  win 23.5 1800004000 | bash "$RC" write
  HUD_RATE_NOW=1800000900 bash -c 'printf "{\"seven_day\":{\"used_percentage\":9,\"resets_at\":1800400000}}" | bash "$0" write' "$RC"
  [ "$(wc -l < "$H" | tr -d ' ')" = 1 ]
}

@test "write then history round trip; the autopilot verbs are unchanged" {
  win 23.5 1800004000 | bash "$RC" write
  run bash "$RC" history 1800004000
  [ "$output" = '[{"t":1800000000,"u":23.5}]' ]
  run bash "$RC" read
  [ "$status" -eq 0 ]
  run bash "$RC" path
  [ "$output" = "$CCXP_HUD_CACHE_DIR/rate-limits.json" ]
}

# ---- weekly window (T20261214-821921): a sibling log, one sample per hour, kept 15 days (T20261217-360919) ----

# week USED RESETS -> the stdin of `write` for the seven-day window
week() { printf '{"seven_day":{"used_percentage":%s,"resets_at":%s}}' "$1" "$2"; }
W() { printf '%s' "$CCXP_HUD_CACHE_DIR/rate-history-week.jsonl"; }

@test "weekly: one sample per hour and window, slot start floored, the first wins, mode 600" {
  HUD_RATE_NOW=1800000100 bash -c "$(declare -f week); week 23.5 1800400000 | bash '$RC' write"
  HUD_RATE_NOW=1800001700 bash -c "$(declare -f week); week 55 1800400000 | bash '$RC' write"
  [ "$(cat "$(W)")" = '{"t":1800000000,"u":23.5,"r":1800400000}' ]
  [ "$(mode "$(W)")" = 600 ]
  HUD_RATE_NOW=1800003600 bash -c "$(declare -f week); week 56 1800400000 | bash '$RC' write"
  [ "$(jq -c '[.t, .u]' "$(W)" | tr '\n' ' ')" = '[1800000000,23.5] [1800003600,56] ' ]
  [ ! -e "$H" ]
}

@test "weekly: one write with both windows logs both files; the five-hour lines keep their shape" {
  printf '{"five_hour":{"used_percentage":10,"resets_at":1800004000},"seven_day":{"used_percentage":41,"resets_at":1800400000}}' | bash "$RC" write
  [ "$(cat "$H")" = '{"t":1800000000,"u":10,"r":1800004000}' ]
  [ "$(cat "$(W)")" = '{"t":1800000000,"u":41,"r":1800400000}' ]
  [ ! -d "$CCXP_HUD_CACHE_DIR/rate-history-week.lock" ]
}

@test "weekly: a snapshot without the seven-day window adds no weekly sample (a carried-over window is not a live reading)" {
  week 9 1800400000 | bash "$RC" write
  HUD_RATE_NOW=1800007200 bash -c "$(declare -f win); win 5 1800010000 | bash '$RC' write"
  [ "$(wc -l < "$(W)" | tr -d ' ')" = 1 ]
}

@test "weekly: retention keeps more than 14 days (15) and prunes older lines on write" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  old=$(( 1800000000 - 15 * 86400 - 3600 ))
  keep=$(( 1800000000 - 14 * 86400 - 3600 ))
  printf '{"t":%s,"u":5,"r":1800400000}\n{"t":%s,"u":6,"r":1800400000}\n' "$old" "$keep" > "$(W)"
  week 20 1800400000 | bash "$RC" write
  [ "$(jq -r '.t' "$(W)" | tr '\n' ' ')" = "$keep 1800000000 " ]
}

@test "weekly: a full 15 days of hourly samples fits under the size cap with nothing dropped" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  awk -v s=1798707600 'BEGIN { for (i = 0; i < 359; i++) printf "{\"t\":%d,\"u\":99.9,\"r\":1800400000}\n", s + i * 3600 }' > "$(W)"
  week 20 1800400000 | bash "$RC" write
  [ "$(wc -l < "$(W)" | tr -d ' ')" = 360 ]
  [ "$(wc -c < "$(W)" | tr -d ' ')" -le 65536 ]
}

@test "weekly: the size cap drops the oldest lines first" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  awk -v s=1799900000 'BEGIN { for (i = 0; i < 3000; i++) printf "{\"t\":%d,\"u\":%d,\"r\":1800400000}\n", s + i, i % 100 }' > "$(W)"
  week 20 1800400000 | bash "$RC" write
  [ "$(wc -c < "$(W)" | tr -d ' ')" -le 65536 ]
  [ "$(tail -n 1 "$(W)")" = '{"t":1800000000,"u":20,"r":1800400000}' ]
  [ "$(head -n 1 "$(W)" | jq -r .t)" -gt 1799900000 ]
}

@test "history-week: samples of the live weekly window only; history stays five-hour only" {
  printf '{"five_hour":{"used_percentage":10,"resets_at":1800004000},"seven_day":{"used_percentage":41,"resets_at":1800400000}}' | bash "$RC" write
  run bash "$RC" history-week 1800400030
  [ "$status" -eq 0 ]
  [ "$output" = '[{"t":1800000000,"u":41}]' ]
  run bash "$RC" history 1800400000
  [ -z "$output" ]
  run bash "$RC" history-week 1800004000
  [ -z "$output" ]
  run bash "$RC" history-week
  [ "$status" -eq 64 ]
}

@test "weekly: a held weekly lock skips only the weekly sample" {
  mkdir -p "$CCXP_HUD_CACHE_DIR/rate-history-week.lock"
  printf '{"five_hour":{"used_percentage":10,"resets_at":1800004000},"seven_day":{"used_percentage":41,"resets_at":1800400000}}' | bash "$RC" write
  [ -f "$H" ]
  [ ! -e "$(W)" ]
}

@test "weekly: rate-limits.json keeps its shape" {
  printf '{"seven_day":{"used_percentage":41,"resets_at":1800400000}}' | bash "$RC" write
  [ "$(jq -cS . "$CCXP_HUD_CACHE_DIR/rate-limits.json")" = '{"seven_day":{"as_of":1800000000,"changed_at":1800000000,"resets_at":1800400000,"used_percentage":41},"version":1,"written_at":1800000000}' ]
}

@test "write: the sample is the reading just sent, not a window kept from the old file (account switch, earlier reset)" {
  printf '{"five_hour":{"used_percentage":80,"resets_at":1800009000},"seven_day":{"used_percentage":90,"resets_at":1800500000}}' | bash "$RC" write
  export HUD_RATE_NOW=1800003600
  printf '{"five_hour":{"used_percentage":3,"resets_at":1800007000},"seven_day":{"used_percentage":5,"resets_at":1800300000}}' | bash "$RC" write
  run bash "$RC" history-week 1800300000
  [ "$output" = '[{"t":1800003600,"u":5}]' ]
  run bash "$RC" history 1800007000
  [ "$output" = '[{"t":1800003600,"u":3}]' ]
}

@test "write: the log takes the newer reading of the shared file, not an idle session's older one" {
  week 40 1800400000 | bash "$RC" write
  export HUD_RATE_NOW=1800003600
  printf '{"seven_day":{"used_percentage":12,"resets_at":1800400000,"as_of":1799990000}}' | bash "$RC" write
  run bash "$RC" history-week 1800400000
  [ "$output" = '[{"t":1800000000,"u":40},{"t":1800003600,"u":40}]' ]
}

# ---- rounds (T20261217-360919): the newest windows of a log, so the HUD can draw the one before and keep an expired one ----

@test "rounds: newest window first, samples oldest first, lines whose reset is within 60 s are one window" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  printf '%s\n' '{"t":1799990000,"u":60,"r":1800000000}' '{"t":1799980000,"u":20,"r":1799999970}' \
    '{"t":1800001000,"u":5,"r":1800018000}' 'not json' '{"t":"x","u":1,"r":1800018000}' > "$H"
  run bash "$RC" rounds
  [ "$status" -eq 0 ]
  [ "$output" = '[{"r":1800018000,"s":[{"t":1800001000,"u":5}]},{"r":1800000000,"s":[{"t":1799980000,"u":20},{"t":1799990000,"u":60}]}]' ]
}

@test "rounds: at most three windows, the newest ones" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  for i in 1 2 3 4 5; do printf '{"t":%s,"u":%s,"r":%s}\n' "$((1800000000 + i))" "$i" "$((1800000000 + i * 18000))"; done > "$H"
  run bash "$RC" rounds
  [ "$(jq -c '[.[].s[0].u]' <<<"$output")" = '[5,4,3]' ]
}

@test "rounds-week: reads the weekly log only; no log or an empty one prints nothing" {
  run bash "$RC" rounds
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  week 41 1800400000 | bash "$RC" write
  run bash "$RC" rounds-week
  [ "$output" = '[{"r":1800400000,"s":[{"t":1800000000,"u":41}],"u":41}]' ]
  run bash "$RC" rounds
  [ -z "$output" ]
  : > "$(W)"
  run bash "$RC" rounds-week
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "rounds: the last window survives its own reset (an expired window is still there to draw)" {
  win 80 1800004000 | bash "$RC" write
  HUD_RATE_NOW=1800010000 run bash "$RC" rounds
  [ "$output" = '[{"r":1800004000,"s":[{"t":1800000000,"u":80}],"u":80}]' ]
}

@test "rounds: the window rate-limits.json holds carries its newer percent (the log keeps a slot's first sample)" {
  win 10 1800004000 | bash "$RC" write
  HUD_RATE_NOW=1800000600 bash -c "$(declare -f win); win 55 1800004000 | bash '$RC' write"
  run bash "$RC" rounds
  [ "$output" = '[{"r":1800004000,"s":[{"t":1800000000,"u":10}],"u":55}]' ]
  echo 'garbage' > "$CCXP_HUD_CACHE_DIR/rate-limits.json"
  run bash "$RC" rounds
  [ "$output" = '[{"r":1800004000,"s":[{"t":1800000000,"u":10}]}]' ]
}
