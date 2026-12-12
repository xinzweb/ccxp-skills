#!/usr/bin/env bats
# Tests for biz-review/scripts/biz-review.sh and biz_review.py: config parsing, queue-health,
# email-query, email-flag and assemble. Hermetic: fixture files only, no network.

bats_require_minimum_version 1.5.0
load test_helper

BR="$REPO_ROOT/biz-review/scripts/biz-review.sh"

setup() {
  CFG="$BATS_TEST_TMPDIR/cfg.yml"
}

cfg() { printf '%s\n' "$1" >"$CFG"; chmod 600 "$CFG"; run --separate-stderr bash "$BR" config --config "$CFG"; }

@test "config: sections come back in order with kind, args and note" {
  cfg $'sections:\n  - skill: acme-skills:biz-cost\n    args: "--x 1"\n    note: red above 95\n  - skill: queue-health\n  - skill: email-digest\n    name: mail\n    args: "--label a/b --days 3"'
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'1\tbiz-cost\tskill\tacme-skills:biz-cost\t--x 1\tred above 95' ]
  [ "${lines[1]}" = $'2\tqueue-health\tbuiltin\tqueue-health\t-\t-' ]
  [ "${lines[2]}" = $'3\tmail\tbuiltin\temail-digest\t--label a/b --days 3\t-' ]
}

@test "config: missing file exits 2; bad entries exit 1 with a message" {
  run --separate-stderr bash "$BR" config --config "$BATS_TEST_TMPDIR/none.yml"
  [ "$status" -eq 2 ]
  cfg $'sections:\n  - skill: "Bad Name"'
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"bad skill name"* ]]
  cfg $'sections:\n  - skill: queue-health\n  - skill: queue-health'
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"must be unique"* ]]
  cfg $'sections: []'
  [ "$status" -eq 1 ]
  cfg $'sections:\n  - {skill: queue-health, colour: red}\nextra: 1'
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"unknown top-level key 'extra'"* ]]
}

@test "config: a mode looser than 600 only warns" {
  printf 'sections:\n  - skill: queue-health\n' >"$CFG"; chmod 644 "$CFG"
  run --separate-stderr bash "$BR" config --config "$CFG"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"not mode 600"* ]]
}

hub_json() {
  cat >"$BATS_TEST_TMPDIR/hub.json" <<'J'
{"hub":"h","members":[{"slug":"a"},{"slug":"b"}],"warnings":[],"tasks":[
 {"repo":"a","id":"T20261120-111111","claimed_by":"cc1-x:1","gated":false},
 {"repo":"a","id":"T20261210-222222","claimed_by":"cc1-y:2","gated":false},
 {"repo":"b","id":"T20261001-333333","claimed_by":"","gated":true},
 {"repo":"b","id":"T20261208-444444","claimed_by":"","gated":false}]}
J
}

@test "queue-health: counts stale claims and old tasks by id date" {
  hub_json
  run bash "$BR" queue-health --input "$BATS_TEST_TMPDIR/hub.json" --today 2026-12-11
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATUS: amber"* ]]
  [[ "$output" == *"4 open across 2 repos; 1 claimed on tasks over 14d old; 1 unclaimed over 30d old; 1 gated"* ]]
  [[ "$output" == *"ACTION: Release or finish stale claims, oldest a:T20261120-111111"* ]]
  [[ "$output" == *"ACTION: Close, park or schedule tasks over 30d old, oldest b:T20261001-333333"* ]]
}

@test "queue-health: a clean hub is green; many stale claims are red" {
  echo '{"members":[],"tasks":[]}' >"$BATS_TEST_TMPDIR/e.json"
  run bash "$BR" queue-health --input "$BATS_TEST_TMPDIR/e.json" --today 2026-12-11
  [[ "$output" == *"STATUS: green"* ]]
  printf '{"members":[],"tasks":[%s]}' \
    '{"id":"T20261001-1","claimed_by":"a"},{"id":"T20261002-1","claimed_by":"b"},{"id":"T20261003-1","claimed_by":"c"}' >"$BATS_TEST_TMPDIR/r.json"
  run bash "$BR" queue-health --input "$BATS_TEST_TMPDIR/r.json" --today 2026-12-11
  [[ "$output" == *"STATUS: red"* ]]
}

@test "email-query turns a nested label into a Gmail search" {
  run bash "$BR" email-query --label "ops/needs reply"
  [ "$output" = "label:ops-needs-reply" ]
  run bash "$BR" email-query
  [ "$status" -eq 2 ]
}

@test "email-flag: flags threads waiting over N days, skips ones we answered last" {
  cat >"$BATS_TEST_TMPDIR/t.json" <<'J'
[{"subject":"Quote","from":"a@example.com","last_date":"2026-12-05","last_from_me":false,"deadline":"2026-12-15","amount":"$900"},
 {"subject":"Fresh","from":"b@example.com","last_date":"2026-12-10","last_from_me":false},
 {"subject":"Done","from":"c@example.com","last_date":"2026-11-01","last_from_me":true}]
J
  run bash "$BR" email-flag --days 3 --today 2026-12-11 --input "$BATS_TEST_TMPDIR/t.json"
  [[ "$output" == *"STATUS: amber"* ]]
  [[ "$output" == *"3 needs-reply threads; 1 waiting over 3d"* ]]
  [[ "$output" == *"ACTION: Reply to a@example.com about 'Quote' (6d waiting; due 2026-12-15; amount \$900)"* ]]
}

@test "email-flag: over 2N days is red; no threads is green; reads stdin" {
  echo '[{"subject":"Old","from":"a@example.com","last_date":"2026-12-01","last_from_me":false}]' | {
    run bash "$BR" email-flag --days 3 --today 2026-12-11
    [[ "$output" == *"STATUS: red"* ]]
  }
  echo '[]' | { run bash "$BR" email-flag --days 3 --today 2026-12-11; [[ "$output" == *"STATUS: green"* ]]; }
}

@test "assemble: headline, per-section status, top 3 actions ranked red first" {
  D="$BATS_TEST_TMPDIR/d"; mkdir -p "$D"
  printf 'STATUS: green\nEVIDENCE: fine\nACTION: Do g\n' >"$D/01-soc2.txt"
  printf 'STATUS: red\nEVIDENCE: quota 97 pct\nACTION: Buy less\nACTION: Prune\nACTION: Third\nACTION: Fourth\n' >"$D/02-cost.txt"
  printf 'STATUS: amber\nEVIDENCE: 2 stale\nACTION: Prune\nACTION: Do a\n' >"$D/03-queue.txt"
  printf 'garbage\n' >"$D/04-mail.txt"
  run bash "$BR" assemble --dir "$D" --date 2026-12-11
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "Business review 2026-12-11: RED (1 red, 1 amber, 1 green, 1 unknown)" ]
  [ "${lines[1]}" = "- [GREEN] soc2: fine" ]
  [ "${lines[2]}" = "- [RED] cost: quota 97 pct" ]
  [ "${lines[4]}" = "- [UNKNOWN] mail: no result" ]
  [ "${lines[5]}" = "Top actions:" ]
  [ "${lines[6]}" = "1. Buy less" ]
  [ "${lines[7]}" = "2. Prune" ]
  [ "${lines[8]}" = "3. Third" ]
  [ "${#lines[@]}" -eq 9 ]
}

@test "assemble: an empty or missing dir exits 2" {
  run --separate-stderr bash "$BR" assemble --dir "$BATS_TEST_TMPDIR"
  [ "$status" -eq 2 ]
  run --separate-stderr bash "$BR" assemble
  [ "$status" -eq 2 ]
}

@test "the example config parses" {
  cp "$REPO_ROOT/biz-review/biz-review.example.yml" "$CFG"; chmod 600 "$CFG"
  run --separate-stderr bash "$BR" config --config "$CFG"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
}

@test "a crash in a built-in section becomes STATUS: unknown, not a traceback" {
  run bash "$BR" queue-health --stale-days abc --input "$BATS_TEST_TMPDIR/none.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATUS: unknown"* ]]
  [[ "$output" == *"queue-health failed"* ]]
  echo 'not json' | { run bash "$BR" email-flag; [[ "$output" == *"STATUS: unknown"* ]]; }
}
