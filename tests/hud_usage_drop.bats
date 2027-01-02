#!/usr/bin/env bats
# A usage window the provider sets back (T20261229-272826): the cache accepts the real drop, an idle session's repeat never
# brings an old number back, the rate counts from the drop, and a missing or old reading never loosens the mode.
# Real clock values are replaced by HUD_RATE_NOW everywhere; nothing here waits.

load test_helper
UM="$REPO_ROOT/agent-pairing/scripts/usage-mode.sh"
RC="$REPO_ROOT/hud/scripts/hud-rate-cache.sh"

# The case as it happened: weekly window resetting at R, read at NOW.
R=1798840800
NOW=1798599962
S=1800000000        # a synthetic window start, on a 900 s and a 3600 s slot boundary
W=604800

setup() {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export TZ=UTC
  F="$CCXP_HUD_CACHE_DIR/rate-limits.json"
}

# wr NOW USED AS_OF [RESET]: one write of the weekly window; AS_OF "-" sends no as_of (read just now).
wr() {
  local asof=""
  [ "$3" = - ] || asof=",\"as_of\":$3"
  HUD_RATE_NOW=$1 bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":$2,\"resets_at\":${4:-$((S + W))}$asof}}"
}
week() { jq -c ".seven_day$1" "$F"; }
used() { week .used_percentage; }

# The real series: 50 to 73 % rising, 74 % at 14:00, then five wrong 74 % rows after the drop and one true 4 % row.
real_series() {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  jq -nc --argjson r "$R" '
    ([[1798459200,50],[1798480800,54],[1798502400,58],[1798524000,60],[1798542000,64],[1798560000,69],[1798563600,70],
      [1798567200,72],[1798570800,73]]
     + [range(1798574400; 1798596001; 3600) | [., 74]]
     + [[1798599600,4]])[] | {t: .[0], u: .[1], r: $r}' >"$CCXP_HUD_CACHE_DIR/rate-history-week.jsonl"
}
# cache_as USED: the file an older version left behind (no time of the reading).
cache_as() {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  printf '{"version":1,"written_at":%s,"seven_day":{"used_percentage":%s,"resets_at":%s}}\n' "$NOW" "$1" "$R" >"$F"
}
state_amber() { printf '{"WEEK":{"colour":"AMBER","resets":%s,"clear":null}}\n' "$R" >"$CCXP_HUD_CACHE_DIR/usage-mode.json"; }

# ---- the cache ----

@test "drop: the case as it happened: a stored 74 % gives way to the true 4 % of the same reset time" {
  cache_as 74
  HUD_RATE_NOW=$NOW bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":4,\"resets_at\":$R}}"
  [ "$(used)" = 4 ]
  [ "$(week .dropped_at)" = "$NOW" ]
}

@test "drop: a plan upgraded mid-window (74 % to 0, 3 or 7 %): taken at once, no idle or reloaded session brings 74 back, RED ends" {
  local fresh now=$((S + 300000))
  for fresh in 0 3 7; do
    export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/upgrade-$fresh"
    F="$CCXP_HUD_CACHE_DIR/rate-limits.json"
    wr $now 74 $now
    [ "$(HUD_RATE_NOW=$now bash "$UM")" = RED ]
    wr $((now + 60)) "$fresh" $((now + 60))
    [ "$(HUD_RATE_NOW=$((now + 60)) bash "$UM")" = GREEN ]
    wr $((now + 120)) 74 $now           # an idle session repeats what it saw before
    wr $((now + 180)) 74 0              # a reloaded one does not know how old its 74 is
    [ "$(used)" = "$fresh" ]
    [ "$(HUD_RATE_NOW=$((now + 180)) bash "$UM")" = GREEN ]
  done
}

@test "drop: two sessions writing in turn: the reading that changed last wins, an idle repeat is not news" {
  wr $((S + 100)) 74 $((S + 100))     # A, later idle
  wr $((S + 200)) 4 $((S + 200))      # B after the set back
  [ "$(used)" = 4 ]
  wr $((S + 260)) 74 $((S + 100))     # A repeats what it saw
  [ "$(used)" = 4 ]
  [ "$(jq -r .written_at "$F")" = $((S + 260)) ]
  wr $((S + 300)) 5 $((S + 300))      # B again
  wr $((S + 360)) 74 $((S + 100))
  [ "$(used)" = 5 ]
  wr $((S + 400)) 6 $((S + 400))      # A makes a request: its reading is news again
  [ "$(used)" = 6 ]
}

@test "drop: a set back with a later or an earlier reset time is taken too, and the old number stays away" {
  wr $((S + 100)) 74 $((S + 100))
  wr $((S + 200)) 4 $((S + 200)) $((S + W + 86400))
  [ "$(used)" = 4 ]
  wr $((S + 300)) 2 $((S + 300)) $((S + W - 86400))
  [ "$(week '| [.used_percentage, .resets_at]')" = "[2,$((S + W - 86400))]" ]
  wr $((S + 360)) 74 $((S + 100))
  [ "$(used)" = 2 ]
}

@test "drop: a restarted session's reading of unknown age waits for its first response" {
  wr $((S + 100)) 4 $((S + 100))
  wr $((S + 200)) 74 0                # found already there: nothing says when it was read
  [ "$(used)" = 4 ]
  wr $((S + 300)) 9 $((S + 300))
  [ "$(used)" = 9 ]
}

@test "drop: a reading of unknown age fills an empty or expired window; two of unknown age keep the higher" {
  wr $((S + 100)) 10 0
  [ "$(used)" = 10 ]
  wr $((S + 200)) 30 0
  wr $((S + 300)) 20 0
  [ "$(used)" = 30 ]
  wr $((S + W + 100)) 3 0 $((S + 2 * W))
  [ "$(used)" = 3 ]
}

@test "drop: an account switch: the new account's response wins over the old one's later reset time" {
  wr $((S + 100)) 80 $((S + 100)) $((S + W + 90000))
  wr $((S + 200)) 3 $((S + 200))
  wr $((S + 300)) 80 $((S + 100)) $((S + W + 90000))
  [ "$(week '| [.used_percentage, .resets_at]')" = "[3,$((S + W))]" ]
}

@test "drop: two writers at once: a held lock skips the write and leaves the file as it was" {
  wr $((S + 100)) 10 $((S + 100))
  before=$(cat "$F")
  export HUD_RATE_LOCK_TRIES=2
  mkdir "$CCXP_HUD_CACHE_DIR/rate-limits.lock"
  run wr $((S + 200)) 50 $((S + 200))
  [ "$status" -eq 0 ]
  [ "$(cat "$F")" = "$before" ]
  rmdir "$CCXP_HUD_CACHE_DIR/rate-limits.lock"
  mkdir "$CCXP_HUD_CACHE_DIR/rate-limits.lock"
  touch -t 202001010000 "$CCXP_HUD_CACHE_DIR/rate-limits.lock"   # a dead writer's lock
  wr $((S + 300)) 50 $((S + 300))
  [ "$(used)" = 50 ]
  [ ! -e "$CCXP_HUD_CACHE_DIR/rate-limits.lock" ]
}

@test "drop: writers running together leave the newest reading" {
  wr $((S + 100)) 10 $((S + 100))
  wr $((S + 500)) 40 $((S + 400)) &
  wr $((S + 500)) 41 $((S + 500)) &
  wr $((S + 500)) 39 $((S + 300)) &
  wait
  [ "$(used)" = 41 ]
}

@test "drop: a fall of one point or less is rounding, not a set back; the mark is kept while the window lasts" {
  wr $((S + 100)) 20 $((S + 100))
  wr $((S + 200)) 19.5 $((S + 200))
  [ "$(used)" = 19.5 ]
  [ "$(week .dropped_at)" = null ]
  wr $((S + 300)) 4 $((S + 300))
  wr $((S + 400)) 6 $((S + 400))
  [ "$(week '| [.dropped_at, .dropped_to]')" = "[$((S + 300)),4]" ]
  wr $((S + W + 100)) 1 $((S + W + 100)) $((S + 2 * W))
  [ "$(week .dropped_at)" = null ]
}

@test "drop: the file says when the reading last changed, and how long requests were made since" {
  wr $((S + 100)) 10 $((S + 100))
  wr $((S + 400)) 10 $((S + 400))
  [ "$(week '| [.changed_at, .as_of, .busy_s]')" = "[$((S + 100)),$((S + 400)),300]" ]
  wr $((S + 40000)) 10 $((S + 40000))        # a night in between adds ten minutes at the most
  [ "$(week .busy_s)" = 900 ]
  wr $((S + 40100)) 11 $((S + 40100))
  [ "$(week '| [.changed_at, .busy_s // 0]')" = "[$((S + 40100)),0]" ]
}

@test "drop: the log takes the accepted reading, and a set back replaces the slot's sample" {
  wr $((S + 100)) 74 $((S + 100))
  wr $((S + 200)) 4 $((S + 200))
  wr $((S + 3700)) 74 $((S + 100))           # the idle session, in the next hour
  run bash "$RC" history-week $((S + W))
  [ "$output" = "[{\"t\":$S,\"u\":4},{\"t\":$((S + 3600)),\"u\":4}]" ]
}

# ---- the rate and the mode ----

@test "mode: the real series: 74 % was AMBER, the accepted 4 % is GREEN at once, with the rate counted from the drop" {
  real_series
  cache_as 74
  state_amber
  [ "$(HUD_RATE_NOW=1798596000 bash "$UM" --no-write)" = AMBER ]
  HUD_RATE_NOW=$NOW bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":4,\"resets_at\":$R}}"
  HUD_RATE_NOW=$NOW run bash "$UM" --explain
  [ "${lines[0]}" = GREEN ]
  [[ "${lines[3]}" == "WEEK: used 4% rate 0%/h "* ]]
  # two points an hour later: the rate is what was used since the drop over the 16.8 h floor, not since the window began
  HUD_RATE_NOW=$((NOW + 3600)) bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":6,\"resets_at\":$R}}"
  HUD_RATE_NOW=$((NOW + 3600)) run bash "$UM" --json --no-write
  [ "$(jq -r '.windows[1] | "\(.used) \(.rate_pct_h) \(.colour)"' <<<"$output")" = "6 0.1 GREEN" ]
}

@test "mode: the live files after the cache file was set aside: old 74 % rows do not disturb a 4 % reading" {
  real_series
  HUD_RATE_NOW=$NOW bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":4,\"resets_at\":$R}}"
  [ "$(week .dropped_at)" = null ]
  HUD_RATE_NOW=$((NOW + 3600)) bash "$RC" write <<<"{\"seven_day\":{\"used_percentage\":6,\"resets_at\":$R}}"
  HUD_RATE_NOW=$((NOW + 3600)) run bash "$UM" --json --no-write
  [ "$(jq -r '.windows[1] | "\(.rate_pct_h) \(.colour)"' <<<"$output")" = "0.1 GREEN" ]
}

@test "mode: a fast burn after a set back is seen" {
  wr $((S + 3600)) 74 $((S + 3600))
  wr $((S + 90000)) 4 $((S + 90000))
  wr $((S + 126000)) 30 $((S + 126000))      # 26 points in ten hours
  HUD_RATE_NOW=$((S + 126000)) run bash "$UM" --json --no-write
  [ "$(jq -r '.windows[1] | "\(.rate_pct_h) \(.colour)"' <<<"$output")" = "1.5 AMBER" ]
}

@test "mode: a burn after a fall that only the log shows is not hidden by the samples before it" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  local r=$((S + W)) now=$((S + 302400)) t
  # 74 % until two hours ago, then 0 to 20 %: counted over one cell (16.8 h) that still runs out before the reset
  for t in "$((now - 90000)):70" "$((now - 10800)):74" "$((now - 7200)):0" "$((now - 3600)):10"; do
    printf '{"t":%s,"u":%s,"r":%s}\n' "${t%:*}" "${t#*:}" "$r"
  done >"$CCXP_HUD_CACHE_DIR/rate-history-week.jsonl"
  wr "$now" 20 "$now"
  HUD_RATE_NOW=$now run bash "$UM" --json --no-write
  [ "$(jq -r '.windows[1] | "\(.runout_h != null) \(.colour)"' <<<"$output")" = "true AMBER" ]
}

@test "mode: an old reading does not loosen by itself; a fresh response does" {
  wr $S 0 $S
  wr $((S + 1800)) 10 $((S + 1800))
  wr $((S + 3600)) 20 $((S + 3600))
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM" --no-write)" = AMBER ]
  # days without a response: the rate must not decay toward GREEN
  [ "$(HUD_RATE_NOW=$((S + 400000)) bash "$UM" --no-write)" = AMBER ]
  wr $((S + 400000)) 20 $((S + 400000))
  [ "$(HUD_RATE_NOW=$((S + 400000)) bash "$UM" --no-write)" = GREEN ]
}

@test "mode: a live lower reading loosens at once, without the ten minute hold" {
  wr $S 0 $S
  wr $((S + 3600)) 70 $((S + 3600))
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = RED ]
  wr $((S + 3700)) 2 $((S + 3700))
  [ "$(HUD_RATE_NOW=$((S + 3700)) bash "$UM")" = GREEN ]
}

@test "mode: a window that went missing keeps its colour until its reset has passed" {
  wr $S 0 $S
  wr $((S + 3600)) 60 $((S + 3600))
  [ "$(HUD_RATE_NOW=$((S + 3600)) bash "$UM")" = RED ]
  printf '{"version":1,"written_at":%s}\n' "$S" >"$F"
  [ "$(HUD_RATE_NOW=$((S + 3700)) bash "$UM")" = RED ]
  [ "$(HUD_RATE_NOW=$((S + 3800)) bash "$UM")" = RED ]      # and the state still knows it on the next call
  [ "$(HUD_RATE_NOW=$((S + W + 1)) bash "$UM")" = GREEN ]
}

@test "mode: an unknown window has no number: used is null and --explain says --" {
  wr $((S + 3600)) 40 $((S + 3600))
  HUD_RATE_NOW=$((S + 3600)) run bash "$UM" --json --no-write
  [ "$(jq -c '.windows[0] | [.known, .used, .rate_pct_h]' <<<"$output")" = '[false,null,null]' ]
  HUD_RATE_NOW=$((S + 3600)) run bash "$UM" --explain --no-write
  [ "${lines[2]}" = "DAY: -- unknown, no live window, GREEN" ]
}

@test "mode: --explain says since when the reading is unchanged, and marks one that stayed through hours of requests" {
  wr $((S + 3600)) 10 $((S + 3600))          # S is 2027-01-15 08:00 UTC
  HUD_RATE_NOW=$((S + 3600)) run bash "$UM" --explain --no-write
  [[ "${lines[3]}" == *" · week reading unchanged since 09:00" ]]
  # an idle night: the next morning's one request is no mark
  wr $((S + 80000)) 10 $((S + 80000))
  HUD_RATE_NOW=$((S + 80000)) run bash "$UM" --explain --no-write
  [[ "${lines[3]}" == *"unchanged since 01-15 09:00" ]]
  for i in $(seq 1 18); do wr $((S + 80000 + 600 * i)) 10 $((S + 80000 + 600 * i)); done
  HUD_RATE_NOW=$((S + 90800)) run bash "$UM" --explain --no-write
  [[ "${lines[3]}" == *"unchanged since 01-15 09:00, although requests were made" ]]
  HUD_RATE_NOW=$((S + 90800)) run bash "$UM" --json --no-write
  [ "$(jq -c '.windows[1] | [.since, .stuck, .as_of, .resets]' <<<"$output")" = "[$((S + 3600)),true,$((S + 90800)),$((S + W))]" ]
}

@test "mode: a reading taken in the first 15 minutes of a window does not stay GREEN once that time has passed" {
  local start=$S reset=$((S + 18000))
  HUD_RATE_NOW=$((start + 600)) bash "$RC" write <<<"{\"five_hour\":{\"used_percentage\":10,\"resets_at\":$reset,\"as_of\":$((start + 600))}}"
  [ "$(HUD_RATE_NOW=$((start + 600)) bash "$UM")" = GREEN ]      # the warm-up
  [ "$(HUD_RATE_NOW=$((start + 901)) bash "$UM")" = AMBER ]      # nobody asked since: the window is older all the same
  [ "$(HUD_RATE_NOW=$((start + 14400)) bash "$UM" --no-write)" = AMBER ]
}

@test "drop: a bad value in the stored file never blocks a new reading" {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  # a clock that was ahead: as_of far in the future
  printf '{"seven_day":{"used_percentage":74,"resets_at":%s,"as_of":%s}}\n' $((S + W)) $((S + W + 99999)) >"$F"
  wr $((S + 100)) 4 $((S + 100))
  [ "$(used)" = 4 ]
  # a number that is not one, in every field, with the same percent
  printf '{"seven_day":{"used_percentage":4,"resets_at":"x","as_of":"x","changed_at":"x","busy_s":"x","missed_at":"x","dropped_at":"x","dropped_to":[1]}}\n' >"$F"
  wr $((S + 200)) 4 $((S + 200))
  [ "$(week '| [.used_percentage, .resets_at, .as_of, .changed_at, .busy_s, .dropped_at]')" = "[4,$((S + W)),$((S + 200)),$((S + 200)),null,null]" ]
}

@test "drop: a window that responses no longer report is marked as requests go by, and kept until its reset" {
  both() { HUD_RATE_NOW=$1 bash "$RC" write <<<"{\"five_hour\":{\"used_percentage\":4,\"resets_at\":$((S + 18000)),\"as_of\":$1},\"seven_day\":{\"used_percentage\":20,\"resets_at\":$((S + W)),\"as_of\":$1}}"; }
  both $((S + 100))
  local t
  for t in $(seq $((S + 700)) 600 $((S + 11500))); do wr "$t" 21 "$t"; done     # three hours of responses without it
  [ "$(jq -c '.five_hour | [.used_percentage, .as_of, .busy_s]' "$F")" = "[4,$((S + 100)),11400]" ]
  HUD_RATE_NOW=$((S + 11500)) run bash "$UM" --explain --no-write
  [[ "$output" == *"day reading unchanged since"*"although requests were made"* ]]
  wr $((S + 11600)) 21 $((S + 100))                                             # an idle repeat adds nothing
  [ "$(jq .five_hour.busy_s "$F")" = 11400 ]
}

@test "drop: busy time is counted once: a session that repeats an old reading between misses adds none of it again" {
  five() { HUD_RATE_NOW=$1 bash "$RC" write <<<"{\"five_hour\":{\"used_percentage\":4,\"resets_at\":$((S + 18000)),\"as_of\":$2},\"seven_day\":{\"used_percentage\":20,\"resets_at\":$((S + W)),\"as_of\":$2}}"; }
  five $((S + 100)) $((S + 100))
  local t
  # A, idle since S+100, and B, which lacks the five-hour window and last answered at S+700, rewrite once a minute
  for t in $(seq $((S + 760)) 60 $((S + 1900))); do
    wr "$t" 20 $((S + 700))
    five $((t + 30)) $((S + 100))
  done
  [ "$(jq .five_hour.busy_s "$F")" = 600 ]
}
