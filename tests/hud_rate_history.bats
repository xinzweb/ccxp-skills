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
