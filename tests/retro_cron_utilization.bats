#!/usr/bin/env bats
# retro/scripts/cron-utilization.sh — /retro Phase 1 step 11 (per-day active minutes, max cost,
# tool calls, stop reason, preflight ratio). Offline: fixture logs written under $BATS_TEST_TMPDIR;
# no real ccxp-*.log file is read.

load test_helper

S="$REPO_ROOT/retro/scripts/cron-utilization.sh"

setup() {
  LD="$BATS_TEST_TMPDIR/logs"; mkdir -p "$LD"
}

# day_log <YYYYMMDD>: a full-gate day. 3 DONE lines (95.4s + 600s + 1204.6s = 1900s = 31.67 -> 32 min),
# cumulative costs 1.50 / 4.25 / 12.75 (max wins), 4 TOOL lines, two STOPPED lines (the last wins),
# 3 actionable and 5 idle preflights.
day_log() {
  cat > "$LD/ccxp-$1.log" <<'L'
[10:00:00] PREFLIGHT actionable
[10:00:05] TOOL Bash
[10:01:40] DONE duration=95.4s cost=$1.50
[10:02:00] STOPPED reason=idle
[11:00:00] PREFLIGHT idle
[12:00:00] PREFLIGHT idle
[13:00:00] PREFLIGHT actionable
[13:00:01] TOOL Read
[13:00:02] TOOL Edit
[13:10:02] DONE duration=600s cost=$4.25
[14:00:00] PREFLIGHT idle
[15:00:00] PREFLIGHT idle
[16:00:00] PREFLIGHT actionable
[16:00:01] TOOL Bash
[16:20:05] DONE duration=1204.6s cost=$12.75
[16:20:06] STOPPED reason=budget_exhausted
[17:00:00] PREFLIGHT idle
L
}

run_cu() { run bash "$S" "$@"; }

@test "one full day: summed active minutes, max cost, tool count, last stop reason, preflight ratio" {
  day_log 20261210
  run_cu "$LD"
  [ "$status" -eq 0 ]
  [ "$output" = '20261210 active=32min cost=$12.75 tools=4 stop=budget_exhausted preflight=3/8' ]
}

@test "cost is the maximum, not the last or the sum" {
  printf '[1] DONE duration=60s cost=$9.00\n[2] DONE duration=60s cost=$3.00\n' > "$LD/ccxp-20261211.log"
  run_cu "$LD"
  [ "$output" = '20261211 active=2min cost=$9.00 tools=0 stop=- preflight=0/0' ]
}

@test "a pre-gate log without PREFLIGHT lines prints preflight=0/0 and no STOPPED prints stop=-" {
  printf '[1] TOOL Bash\n[2] DONE duration=45s cost=$0.50\n' > "$LD/ccxp-20261209.log"
  run_cu "$LD"
  [ "$output" = '20261209 active=1min cost=$0.50 tools=1 stop=- preflight=0/0' ]
}

@test "an empty log prints zeros" {
  : > "$LD/ccxp-20261208.log"
  run_cu "$LD"
  [ "$status" -eq 0 ]
  [ "$output" = '20261208 active=0min cost=$0 tools=0 stop=- preflight=0/0' ]
}

@test "days print in date order" {
  day_log 20261212; day_log 20261210; day_log 20261211
  run_cu "$LD"
  [ "$(printf '%s\n' "$output" | cut -d' ' -f1 | tr '\n' ' ')" = '20261210 20261211 20261212 ' ]
}

@test "--since keeps days on or after the date (date form and ISO timestamp form)" {
  day_log 20261209; day_log 20261210; day_log 20261211
  run_cu "$LD" --since 2026-12-10
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 2 ]
  [[ "$output" != *20261209* ]]
  run_cu "$LD" --since 2026-12-11T08:30:00Z
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 1 ]
  [[ "$output" == 20261211* ]]
}

@test "a window with no day prints nothing and exits 0" {
  day_log 20261201
  run_cu "$LD" --since 2026-12-10
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a .log.gz archive is read, and the .log wins when both exist for a day" {
  printf '[1] TOOL Bash\n[2] TOOL Bash\n[3] DONE duration=120s cost=$2.00\n' | gzip > "$LD/ccxp-20261207.log.gz"
  day_log 20261210
  printf '[1] TOOL Bash\n' | gzip > "$LD/ccxp-20261210.log.gz"
  run_cu "$LD"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'20261207 active=2min cost=$2.00 tools=2 stop=- preflight=0/0\n20261210 active=32min'* ]]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 2 ]
}

@test "a corrupt .log.gz skips only its own day, with a note on stderr" {
  day_log 20261209; day_log 20261211
  printf 'not gzip data\n' > "$LD/ccxp-20261210.log.gz"
  # no `run` flags: CI's apt bats may predate --separate-stderr (bats 1.5)
  out="$(bash "$S" "$LD" 2>"$BATS_TEST_TMPDIR/err")"
  [ "$(printf '%s\n' "$out" | cut -d' ' -f1 | tr '\n' ' ')" = '20261209 20261211 ' ]
  grep -q 'skipped 20261210' "$BATS_TEST_TMPDIR/err"
}

@test "names that are not ccxp-<8 digits>.log are skipped" {
  day_log 20261210
  cp "$LD/ccxp-20261210.log" "$LD/ccxp-latest.log"
  cp "$LD/ccxp-20261210.log" "$LD/ccxp-20261210.log.bak"
  run_cu "$LD"
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 1 ]
}

@test "usage errors exit 2, a missing log dir exits 3" {
  run_cu
  [ "$status" -eq 2 ]
  run_cu "$LD" --bogus
  [ "$status" -eq 2 ]
  run_cu "$LD" --since
  [ "$status" -eq 2 ]
  run_cu "$LD" --since yesterday
  [ "$status" -eq 2 ]
  run_cu "$LD" "$LD"
  [ "$status" -eq 2 ]
  run_cu "$BATS_TEST_TMPDIR/nope"
  [ "$status" -eq 3 ]
}

@test "--help prints the header and exits 0; the script is sourceable without running" {
  run_cu --help
  [ "$status" -eq 0 ]
  [[ "$output" == *cron-utilization* ]]
  run bash -c "source '$S'; declare -F cron-utilization"
  [ "$status" -eq 0 ]
  [ "$output" = cron-utilization ]
}

@test "parity: same lines as the inline loop retro/SKILL.md step 11 used before this script" {
  day_log 20261210
  printf '[1] TOOL Bash\n[2] DONE duration=45s cost=$0.50\n' > "$LD/ccxp-20261209.log"
  : > "$LD/ccxp-20261208.log"
  CCXP_LOG_DIR="$LD"
  old=$(for f in "$CCXP_LOG_DIR"/ccxp-*.log; do
    day=${f#*ccxp-}; day=${day%.log}
    act=$(grep -oE 'duration=[0-9.]+s' "$f" | tr -d 'duration=s' | awk '{s+=$1} END{printf "%.0f", s/60}')
    cost=$(grep -oE 'cost=\$[0-9.]+' "$f" | tr -d 'cost=$' | sort -n | tail -1)
    tools=$(grep -c '] TOOL ' "$f")
    stop=$(grep -oE 'STOPPED reason=[a-z_]+' "$f" | tail -1 | sed 's/.*=//')
    skips=$(grep -c 'PREFLIGHT idle' "$f"); fires=$(grep -c 'PREFLIGHT actionable' "$f")
    echo "$day active=${act:-0}min cost=\$${cost:-0} tools=$tools stop=${stop:--} preflight=$fires/$((fires+skips))"
  done || true)
  run_cu "$LD"
  [ "$status" -eq 0 ]
  [ "$output" = "$old" ]
}
