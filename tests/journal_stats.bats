#!/usr/bin/env bats
# Tests for hud/scripts/journal-stats.sh (T20261215-384299): tasks finished in the last 24 h and the rolling 28-day
# average per day, counted from dev/JOURNAL of origin/<default>. Fixture repos only (mktemp-based BATS_TEST_TMPDIR).

load test_helper
JS="$REPO_ROOT/hud/scripts/journal-stats.sh"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"

# Fixed clock: 2026-12-15 12:00:00 UTC; TZ=UTC so local dates equal UTC dates.
NOW=1797336000

setup() {
  export TZ=UTC
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  REPO="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$REPO"
  git -C "$REPO" init -q -b main
  git -C "$REPO" config user.email t@example.com
  git -C "$REPO" config user.name t
}

# $1 relative path under the repo, $2 commit time (ISO, UTC); call in chronological order, as a real history is
mk() {
  mkdir -p "$REPO/$(dirname "$1")"
  printf 'x\n' > "$REPO/$1"
  git -C "$REPO" add "$1"
  GIT_AUTHOR_DATE="$2" GIT_COMMITTER_DATE="$2" git -C "$REPO" commit -q -m "$1"
}

# point origin/main at HEAD without a network remote
publish() { git -C "$REPO" update-ref refs/remotes/origin/main HEAD; }

stats() { LEDGER_NOW=$NOW run bash "$JS" --repo "$REPO" "$@"; }

@test "24 h count uses the add-commit time; the average divides the entries of the 28-day window by 28" {
  mk dev/JOURNAL/2026-11-17-T20261117-000005-e.md 2026-11-17T10:00:00Z   # one day before the window
  mk dev/JOURNAL/2026-11-18-T20261118-000004-d.md 2026-11-18T10:00:00Z   # first day of the window
  mk dev/JOURNAL/2026-12-14-T20261214-000003-c.md 2026-12-14T11:00:00Z   # outside 24 h (25 h ago)
  mk dev/JOURNAL/2026-12-14-T20261214-000002-b.md 2026-12-14T13:00:00Z   # inside (23 h ago)
  mk dev/JOURNAL/2026-12-15-T20261215-000001-a.md 2026-12-15T10:00:00Z   # inside
  publish
  stats --json
  [ "$status" -eq 0 ]
  [ "$(jq -c . <<<"$output")" = '{"finished_24h":2,"avg_finished_day":0.14,"window_days":28,"trend":"up"}' ]
  stats
  [ "$output" = "24h: 2 finished · 28d average 0.1/day" ]
}

@test "archived entries count; a digest and a non-task note do not; one name counts once" {
  mk dev/JOURNAL/archive/2026-10/2026-10-01-T20261001-000009-old.md 2026-10-01T10:00:00Z   # before the window: widens the span only
  mk dev/JOURNAL/archive/2026-11/2026-11-20-T20261120-000001-a.md 2026-11-20T10:00:00Z
  mk dev/JOURNAL/2026-12-01-T20261201-000002-b.md 2026-12-01T10:00:00Z
  mk dev/JOURNAL/2026-11-digest.md 2026-12-01T10:00:00Z
  mk dev/JOURNAL/2026-12-10-daily-summary.md 2026-12-10T10:00:00Z
  mk dev/JOURNAL/2026-12-07-ipm-weekly.md 2026-12-07T10:00:00Z
  mk dev/JOURNAL/archive/2026-11/2026-12-01-T20261201-000002-b.md 2026-12-02T10:00:00Z   # same name again
  publish
  stats --json
  [ "$(jq -c '{avg_finished_day, window_days}' <<<"$output")" = '{"avg_finished_day":0.07,"window_days":28}' ]
}

@test "a compacted entry keeps its original add time: the archive move does not make an old entry new" {
  mk dev/JOURNAL/archive/2026-10/2026-10-01-T20261001-000009-old.md 2026-10-01T10:00:00Z   # widens the span only
  mk dev/JOURNAL/2026-12-14-T20261214-000001-a.md 2026-12-14T08:00:00Z                     # 28 h ago
  mkdir -p "$REPO/dev/JOURNAL/archive/2026-12"
  git -C "$REPO" mv dev/JOURNAL/2026-12-14-T20261214-000001-a.md dev/JOURNAL/archive/2026-12/
  GIT_COMMITTER_DATE=2026-12-15T11:00:00Z git -C "$REPO" commit -q -m compact              # re-added at 1 h ago
  publish
  stats --json
  [ "$(jq .finished_24h <<<"$output")" = "0" ]
  [ "$(jq .avg_finished_day <<<"$output")" = "0.04" ]
}

@test "a journal younger than 28 days divides by its own span and says so" {
  mk dev/JOURNAL/2026-12-07-T20261207-000001-a.md 2026-12-07T10:00:00Z   # span Dec 7..15 = 9 days
  mk dev/JOURNAL/2026-12-09-T20261209-000002-b.md 2026-12-09T10:00:00Z
  mk dev/JOURNAL/2026-12-15-T20261215-000003-c.md 2026-12-15T09:00:00Z
  publish
  stats --json
  [ "$(jq -c '{finished_24h, avg_finished_day, window_days}' <<<"$output")" = '{"finished_24h":1,"avg_finished_day":0.33,"window_days":9}' ]
  stats
  [ "$output" = "24h: 1 finished · 9d average 0.3/day" ]
}

@test "the output never carries a lifetime figure, a total, a first-entry date or a jobs count" {
  mk dev/JOURNAL/2026-12-07-T20261207-000001-a.md 2026-12-07T10:00:00Z
  publish
  stats --json
  [ "$(jq -c 'keys' <<<"$output")" = '["avg_finished_day","finished_24h","trend","window_days"]' ]
  stats
  [[ "$output" != *lifetime* && "$output" != *total* && "$output" != *jobs* && "$output" != *2026-* ]]
}

@test "entries dated after today do not count; no task entry prints nothing" {
  mk dev/JOURNAL/2026-12-20-T20261220-000001-future.md 2026-12-15T10:00:00Z
  mk dev/JOURNAL/2026-12-10-daily-summary.md 2026-12-10T10:00:00Z
  publish
  stats --json
  [ "$(jq .avg_finished_day <<<"$output")" = "0" ]   # the future entry is the only task entry and is not in the window
  rm -rf "$REPO/dev"; git -C "$REPO" rm -rq --cached dev; GIT_COMMITTER_DATE=2026-12-15T10:00:00Z git -C "$REPO" commit -q -m empty; publish
  stats --json
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a file with an impossible date is skipped instead of breaking the count" {
  mk dev/JOURNAL/2026-13-45-T20261345-000001-bogus.md 2026-12-14T10:00:00Z
  mk dev/JOURNAL/2026-12-15-T20261215-000002-a.md 2026-12-15T10:00:00Z
  publish
  stats --json
  [ "$status" -eq 0 ]
  [ "$(jq -c '{finished_24h, window_days}' <<<"$output")" = '{"finished_24h":1,"window_days":1}' ]
}

@test "non-ASCII names are counted (git quoting is off)" {
  git -C "$REPO" config core.quotepath true
  mk dev/JOURNAL/2026-12-15-T20261215-000001-中文.md 2026-12-15T10:00:00Z
  mk dev/JOURNAL/2026-12-15-T20261215-000002-b.md 2026-12-15T11:00:00Z
  publish
  stats --json
  [ "$(jq .finished_24h <<<"$output")" = "2" ]
}

@test "the 24 h edge: exactly now-86400 is out, one second later is in; an entry dated tomorrow by a zone ahead counts" {
  mk dev/JOURNAL/2026-12-14-T20261214-000001-edge.md 2026-12-14T12:00:00Z       # exactly 24 h before NOW: out
  mk dev/JOURNAL/2026-12-14-T20261214-000002-in.md 2026-12-14T12:00:01Z        # 1 s inside
  mk dev/JOURNAL/2026-12-16-T20261216-000003-ahead.md 2026-12-15T11:30:00Z     # dated by an author a zone ahead
  publish
  stats --json
  [ "$(jq .finished_24h <<<"$output")" = "2" ]
}

@test "local dates follow the viewer's time zone: 'today' is the local day of now" {
  mk dev/JOURNAL/2026-12-16-T20261216-000001-a.md 2026-12-15T11:00:00Z
  mk dev/JOURNAL/2026-12-15-T20261215-000002-b.md 2026-12-15T11:30:00Z
  publish
  TZ=Pacific/Auckland stats --json   # NOW is 2026-12-16 01:00 there: both entries are inside the window
  [ "$(jq -c '{finished_24h, window_days}' <<<"$output")" = '{"finished_24h":2,"window_days":2}' ]
  TZ=UTC stats --json                # NOW is 2026-12-15 12:00: the 12-16 entry is ahead of today and not in the average
  [ "$(jq -c '{finished_24h, window_days}' <<<"$output")" = '{"finished_24h":2,"window_days":1}' ]
}

@test "trend compares the 24 h count with the average at one decimal" {
  local i
  mk dev/JOURNAL/2026-11-18-T20261118-000009-first.md 2026-11-18T10:00:00Z   # a full 28-day span
  for i in 1 2 3; do mk "dev/JOURNAL/2026-12-15-T2026121$i-00000$i-x.md" 2026-12-15T0${i}:00:00Z; done
  publish
  stats --json
  [ "$(jq -r .trend <<<"$output")" = "up" ]
  # 28 entries over 28 days (one per day), 1 in the last 24 h: average 1.0, count 1: flat
  rm -rf "$REPO/dev"; git -C "$REPO" rm -rq --cached dev; GIT_COMMITTER_DATE=2026-11-18T00:00:00Z git -C "$REPO" commit -q -m reset
  local d
  for d in $(seq 27 -1 0); do
    local day; day=$(date -u -d "2026-12-15 - $d days" +%F 2>/dev/null || date -u -j -v-"${d}"d -f %F 2026-12-15 +%F)
    mk "dev/JOURNAL/$day-T${day//-/}-000001-x.md" "${day}T08:00:00Z"
  done
  publish
  stats --json
  [ "$(jq -c '{finished_24h, avg_finished_day, trend}' <<<"$output")" = '{"finished_24h":1,"avg_finished_day":1,"trend":"flat"}' ]
}

@test "origin/<default> wins over the working tree; with no remote ref the working tree is read" {
  mk dev/JOURNAL/2026-12-15-T20261215-000001-a.md 2026-12-15T10:00:00Z
  publish
  mk dev/JOURNAL/2026-12-15-T20261215-000002-b.md 2026-12-15T11:00:00Z   # local only, not on origin
  stats --json
  [ "$(jq .finished_24h <<<"$output")" = "1" ]
  git -C "$REPO" update-ref -d refs/remotes/origin/main
  stats --json
  [ "$(jq .finished_24h <<<"$output")" = "2" ]   # working tree: date prefix == today
}

@test "a shallow repository counts by date prefix (no commit times)" {
  mk dev/JOURNAL/2026-12-14-T20261214-000001-a.md 2026-12-14T13:00:00Z   # yesterday: not today
  mk dev/JOURNAL/2026-12-15-T20261215-000002-b.md 2026-12-15T10:00:00Z
  local clone="$BATS_TEST_TMPDIR/shallow"
  git clone -q --depth 1 "file://$REPO" "$clone"
  LEDGER_NOW=$NOW run bash "$JS" --repo "$clone" --json
  [ "$(jq .finished_24h <<<"$output")" = "1" ]
}

@test "no git repo, or no journal, prints nothing and succeeds" {
  LEDGER_NOW=$NOW run bash "$JS" --repo "$BATS_TEST_TMPDIR" --json
  [ "$status" -eq 0 ]; [ -z "$output" ]
  stats --json
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "bad arguments are a usage error" {
  run bash "$JS" --nope
  [ "$status" -eq 2 ]
  run bash "$LEDGER" stats --nope
  [ "$status" -eq 2 ]
  [ "$(grep -c usage <<<"$output")" = "1" ]
}

@test "ledger.sh stats delegates to the journal reader and never reads the start log" {
  mk dev/JOURNAL/2026-12-15-T20261215-000001-a.md 2026-12-15T10:00:00Z
  publish
  mkdir -p "$(dirname "$CCXP_LEDGER_FILE")"
  echo '{"schema":3,"lifetime_jobs":1178,"running":[]}' > "$CCXP_LEDGER_FILE"
  printf '#seed\t1\t2\n%s\t1178\n' "$NOW" > "${CCXP_LEDGER_FILE%.json}-starts.log"
  LEDGER_NOW=$NOW run bash "$LEDGER" stats --repo "$REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "24h: 1 finished · 1d average 1/day" ]
  [[ "$output" != *1178* && "$output" != *lifetime* ]]
}
