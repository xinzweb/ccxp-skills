#!/usr/bin/env bats
# migrate/migrations/7.13.0-autopilot-data-by-slug.sh (T20261214-220182): the autopilot's per-clone dev/.autopilot-* files move to
# <profile>/ccxp-autopilot/<owner>--<repo>/. Scratch dirs only: every path lives under $BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0
load test_helper

U="$REPO_ROOT/migrate/migrations/7.13.0-autopilot-data-by-slug.sh"
M="$REPO_ROOT/migrate/scripts/migrate.sh"

mkrepo() { # <dir> <owner/name|->
  mkdir -p "$1/dev/TODO"; git -C "$1" init -q .; git_identity "$1"
  printf '# q\n' > "$1/dev/TODO/queue.md"
  printf 'dev/.autopilot-*\n' > "$1/.gitignore"
  git -C "$1" add -A; git -C "$1" commit -q -m init
  if [ "$2" != - ]; then git -C "$1" remote add origin "git@github.com:$2.git"; fi
}

setup() {
  umask 022
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_REPOS_FILE="$CLAUDE_CONFIG_DIR/ccxp-repos.json"
  unset CCXP_SESSION CCXP_MIGRATIONS_DIR AUTOPILOT_DATA_DIR
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  WS="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"; mkdir -p "$WS"
  mkrepo "$WS/a1" acme/widget; mkrepo "$WS/a2" acme/widget; mkrepo "$WS/b" acme/gadget
  jq -n --arg a "$WS/a1" --arg b "$WS/a2" --arg c "$WS/b" \
    '{repos: [{path: $a, name: "a1", slug: "acme/widget"}, {path: $b, name: "a2", slug: "acme/widget"}, {path: $c, name: "b", slug: "acme/gadget"}]}' > "$CCXP_REPOS_FILE"
  D="$CLAUDE_CONFIG_DIR/ccxp-autopilot"
  printf '{"schema":2,"status":"off","cycle_count":5}\n' > "$WS/a1/dev/.autopilot-state.json"
  printf '{"daily_cycle_cap":11}\n' > "$WS/a1/dev/.autopilot-config.json"
  printf '{"ts":"2026-12-01T00:00:00Z","outcome":"progress","merged":1,"task":""}\n{"ts":"2026-12-03T00:00:00Z","outcome":"idle","merged":0,"task":""}\n' > "$WS/a1/dev/.autopilot-history.jsonl"
  printf '{"schema":2,"status":"off","cycle_count":9}\n' > "$WS/a2/dev/.autopilot-state.json"
  printf '{"daily_cycle_cap":22}\n' > "$WS/a2/dev/.autopilot-config.json"
  printf '{"ts":"2026-12-02T00:00:00Z","outcome":"progress","merged":2,"task":""}\n{"ts":"2026-12-03T00:00:00Z","outcome":"idle","merged":0,"task":""}\n' > "$WS/a2/dev/.autopilot-history.jsonl"
  touch -t 202612010000 "$WS/a1/dev/.autopilot-state.json" "$WS/a1/dev/.autopilot-config.json"
  touch -t 202612100000 "$WS/a2/dev/.autopilot-state.json" "$WS/a2/dev/.autopilot-config.json"
  printf '{"schema":2,"status":"off","cycle_count":1}\n' > "$WS/b/dev/.autopilot-state.json"
}

mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

@test "detect: due with an old file and no marker; not due without a registry or with nothing to move" {
  run bash "$U" detect; [ "$status" -eq 0 ]
  run bash "$U" title; [ "$output" = "autopilot data by repo" ]
  rm "$CCXP_REPOS_FILE"
  run bash "$U" detect; [ "$status" -ne 0 ]
}

@test "dry-run writes nothing and names the plan" {
  run bash "$U" dry-run
  [[ "$output" == *"acme--widget"* ]]; [[ "$output" == *"copy state"* ]]; [[ "$output" == *"merge history"* ]]
  [ ! -e "$D" ]
}

@test "apply: newest state and config win, histories merge unique and sorted, modes 600/700" {
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ "$(jq -r .cycle_count "$D/acme--widget/state.json")" = 9 ]
  [ "$(jq -r .daily_cycle_cap "$D/acme--widget/config.json")" = 22 ]
  [ "$(wc -l < "$D/acme--widget/history.jsonl" | tr -d ' ')" = 3 ]
  [ "$(jq -r .ts "$D/acme--widget/history.jsonl" | tr '\n' ' ')" = "2026-12-01T00:00:00Z 2026-12-02T00:00:00Z 2026-12-03T00:00:00Z " ]
  [ "$(jq -r .cycle_count "$D/acme--gadget/state.json")" = 1 ]
  for f in state.json config.json history.jsonl migrated.json; do [ "$(mode "$D/acme--widget/$f")" = 600 ]; done
  [ "$(mode "$D/acme--widget")" = 700 ]
}

@test "apply leaves the old files byte-identical and every clone's git status unchanged" {
  before="$(cd "$WS" && cat a1/dev/.autopilot-* a2/dev/.autopilot-* b/dev/.autopilot-* | cksum)"
  s1="$(git -C "$WS/a1" status --porcelain)"
  bash "$U" apply >/dev/null
  [ "$(cd "$WS" && cat a1/dev/.autopilot-* a2/dev/.autopilot-* b/dev/.autopilot-* | cksum)" = "$before" ]
  [ "$(git -C "$WS/a1" status --porcelain)" = "$s1" ]
}

@test "a state saying on or paused is copied as off with its runtime fields cleared, and reported" {
  printf '{"schema":2,"status":"on","cycle_count":99,"slots":{"1":{"task":"T1-2","since":"x"}},"dispatch_clone_path":"/tmp/c","next_wake_at":"2026-12-14T10:00:00Z","holds":{"T20260101-000001":{"kind":"waiting"}},"lifetime_cycles":40}\n' > "$WS/a2/dev/.autopilot-state.json"
  run bash "$U" apply
  [[ "$output" == *"note: state: the autopilot was on or paused"* ]]
  [ "$(jq -r .status "$D/acme--widget/state.json")" = off ]
  [ "$(jq -c '[.slots, .dispatch_clone_path, .next_wake_at]' "$D/acme--widget/state.json")" = '[{},null,null]' ]
  [ "$(jq -r '.holds | keys[0]' "$D/acme--widget/state.json")" = T20260101-000001 ]
  [ "$(jq -r .lifetime_cycles "$D/acme--widget/state.json")" = 40 ]
  [ "$(jq -r .status "$WS/a2/dev/.autopilot-state.json")" = on ]
  [ -f "$D/acme--widget/config.json" ] && [ -f "$D/acme--widget/history.jsonl" ]
  [ "$(jq -r '.skipped | length' "$D/acme--widget/migrated.json")" = 1 ]
}

@test "an existing history file is merged with the old ones, never replaced" {
  mkdir -p "$D/acme--widget"; printf '{"ts":"2026-12-12T00:00:00Z","outcome":"progress","merged":4,"task":""}\n' > "$D/acme--widget/history.jsonl"
  bash "$U" apply >/dev/null
  [ "$(wc -l < "$D/acme--widget/history.jsonl" | tr -d ' ')" = 4 ]
  [ "$(tail -1 "$D/acme--widget/history.jsonl" | jq -r .ts)" = 2026-12-12T00:00:00Z ]
}

@test "a failed copy writes no marker, exits non-zero and leaves the unit due" {
  mkdir -p "$D/acme--widget"; chmod 500 "$D/acme--widget"
  run bash "$U" apply
  chmod 700 "$D/acme--widget"
  [ "$status" -ne 0 ]
  [ ! -e "$D/acme--widget/migrated.json" ]
  run bash "$U" detect; [ "$status" -eq 0 ]
}

@test "an empty or blank-only legacy history does not fail the migration" {
  : > "$WS/a2/dev/.autopilot-history.jsonl"; printf '\n\n' > "$WS/a1/dev/.autopilot-history.jsonl"
  run bash "$U" apply
  [ "$status" -eq 0 ]
  [ -f "$D/acme--widget/migrated.json" ]
  [ -z "$(ls "$D"/acme--widget/*.tmp.* 2>/dev/null)" ]
}

@test "a clone registered after the marker is not touched by a re-run" {
  bash "$U" apply >/dev/null
  mkrepo "$WS/a3" acme/widget
  printf '{"schema":2,"status":"off","cycle_count":123}\n' > "$WS/a3/dev/.autopilot-state.json"
  jq --arg p "$WS/a3" '.repos += [{path: $p, name: "a3", slug: "acme/widget"}]' "$CCXP_REPOS_FILE" > "$BATS_TEST_TMPDIR/r" && mv "$BATS_TEST_TMPDIR/r" "$CCXP_REPOS_FILE"
  bash "$U" apply >/dev/null
  [ "$(jq -r .cycle_count "$D/acme--widget/state.json")" = 9 ]
}

@test "copy once: an existing destination file is never replaced" {
  mkdir -p "$D/acme--widget"; printf '{"schema":2,"status":"off","cycle_count":777}\n' > "$D/acme--widget/state.json"
  bash "$U" apply >/dev/null
  [ "$(jq -r .cycle_count "$D/acme--widget/state.json")" = 777 ]
}

@test "idempotent: a re-run is a no-op through migrated.json, then not due, verify passes" {
  bash "$U" apply >/dev/null
  sum="$(cat "$D"/acme--widget/state.json "$D"/acme--widget/history.jsonl | cksum)"
  printf '{"ts":"2026-12-09T00:00:00Z","outcome":"idle","merged":0,"task":""}\n' >> "$WS/a1/dev/.autopilot-history.jsonl"
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ "$(cat "$D"/acme--widget/state.json "$D"/acme--widget/history.jsonl | cksum)" = "$sum" ]
  run bash "$U" detect; [ "$status" -ne 0 ]
  run bash "$U" verify; [ "$status" -eq 0 ]
}

@test "verify fails before apply; rollback sets the copied files aside, deletes nothing, and makes it due again" {
  run bash "$U" verify; [ "$status" -ne 0 ]
  bash "$U" apply >/dev/null
  run bash "$U" rollback; [ "$status" -eq 0 ]
  [ -n "$(ls "$D"/acme--widget/state.json.rolled-back-* 2>/dev/null)" ] && [ ! -e "$D/acme--widget/state.json" ]
  [ -n "$(ls "$D"/acme--widget/migrated.json.rolled-back-* 2>/dev/null)" ]
  run bash "$U" detect; [ "$status" -eq 0 ]
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ -f "$D/acme--widget/state.json" ]
}

@test "rollback is refused while the autopilot runs in the new data directory" {
  bash "$U" apply >/dev/null
  jq '.status = "on"' "$D/acme--widget/state.json" > "$BATS_TEST_TMPDIR/s" && mv "$BATS_TEST_TMPDIR/s" "$D/acme--widget/state.json"
  run bash "$U" rollback
  [ "$status" -ne 0 ]; [ -f "$D/acme--widget/state.json" ] && [ -f "$D/acme--widget/migrated.json" ]
}

@test "a clone path with spaces migrates" {
  mkrepo "$WS/sp ace" acme/spaced
  printf '{"schema":2,"status":"off","cycle_count":4}\n' > "$WS/sp ace/dev/.autopilot-state.json"
  jq --arg p "$WS/sp ace" '.repos += [{path: $p, name: "sp", slug: "acme/spaced"}]' "$CCXP_REPOS_FILE" > "$BATS_TEST_TMPDIR/r" && mv "$BATS_TEST_TMPDIR/r" "$CCXP_REPOS_FILE"
  bash "$U" apply >/dev/null
  [ "$(jq -r .cycle_count "$D/acme--spaced/state.json")" = 4 ]
}

@test "the dispatcher lists it, detect names it, and the release docs mention it" {
  run bash "$M" detect
  [[ "$output" == *"7.13.0-autopilot-data-by-slug"* ]]
  grep -q 'autopilot-data-by-slug' "$REPO_ROOT/migrate/SKILL.md"
}
