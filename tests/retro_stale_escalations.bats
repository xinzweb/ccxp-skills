#!/usr/bin/env bats
# retro/scripts/stale-escalations.sh — /retro Phase 1c (Rules A and B, the 14-day surfaced list,
# the three counters). Offline: shared fake gh, a temp threads file and journal dir, pinned clock.
# Nothing real is read, resolved or posted.

load test_helper

S="$REPO_ROOT/retro/scripts/stale-escalations.sh"

setup() {
  FX="$BATS_TEST_TMPDIR/ghfx"; mkdir -p "$FX"
  fake_gh "$FX"
  export STALE_ESCALATIONS_GH=gh
  export NOW=2026-12-15T00:00:00Z
  TF="$BATS_TEST_TMPDIR/threads.json"
  JD="$BATS_TEST_TMPDIR/journal"; mkdir -p "$JD"
  # entries: a (Rule A, merged), b (PR open), c (Rule B), d (A and B), e (stale), f (fresh), g (already resolved)
  cat > "$TF" <<'J'
{
 "T20261001-000001-pr11": {"channel_id":"C","message_ts":"1","type":"approval","summary":"merged pr","sent_at":"2026-12-01T00:00:00Z","resolved":false},
 "T20261001-000002-pr12": {"channel_id":"C","message_ts":"2","type":"approval","summary":"open pr","sent_at":"2026-12-02T00:00:00Z","resolved":false},
 "T20261001-000003": {"channel_id":"C","message_ts":"3","type":"decision","summary":"closed task","sent_at":"2026-12-03T00:00:00Z","resolved":false},
 "T20261001-000004-pr14": {"channel_id":"C","message_ts":"4","type":"approval","summary":"both rules","sent_at":"2026-12-04T00:00:00Z","resolved":false},
 "T20260407-594056": {"channel_id":"C","message_ts":"5","type":"decision","summary":"pick\tbranching model","sent_at":"2026-11-20T08:00:00Z","resolved":false},
 "T20261201-000006": {"channel_id":"C","message_ts":"6","type":"decision","summary":"fresh","sent_at":"2026-12-10T00:00:00Z","resolved":false},
 "T20261001-000007-pr17": {"channel_id":"C","message_ts":"7","type":"approval","summary":"done","sent_at":"2026-11-01T00:00:00Z","resolved":true,"resolved_at":"2026-11-02T00:00:00Z"}
}
J
  touch "$JD/2026-12-05-T20261001-000003-closed-task.md" "$JD/2026-12-06-T20261001-000004-both.md"
  pr 11 MERGED 2026-12-02T10:11:12Z
  pr 12 OPEN null
  pr 14 MERGED 2026-12-05T01:02:03Z
}

# pr <n> <state> <mergedAt|null>
pr() {
  local m="$3"; [ "$m" = null ] || m="\"$m\""
  printf '{"state":"%s","mergedAt":%s}\n' "$2" "$m" > "$FX/pr_view_$1_json_state_mergedAt.json"
}

sweep() { run bash "$S" --threads-file "$TF" --journal-dir "$JD" "$@"; }
field() { jq -r --arg k "$1" ".[\$k].$2" "$TF"; }

@test "Rule A resolves a merged PR at mergedAt with the Phase 1c resolution text" {
  sweep
  [ "$status" -eq 0 ]
  [[ "$output" == *$'resolved-a\tT20261001-000001-pr11\t11\t2026-12-02T10:11:12Z'* ]]
  [ "$(field T20261001-000001-pr11 resolved)" = true ]
  [ "$(field T20261001-000001-pr11 resolved_at)" = 2026-12-02T10:11:12Z ]
  [ "$(field T20261001-000001-pr11 resolution)" = "PR #11 merged 2026-12-02T10:11:12Z — auto-resolved by retro Phase 1c (stale-by-event)" ]
}

@test "an open PR is not resolved by Rule A and is not surfaced while fresh" {
  sweep
  [ "$(field T20261001-000002-pr12 resolved)" = false ]
  [[ "$output" != *T20261001-000002-pr12* ]]
}

@test "Rule B resolves from a journal file, now, with the file name in the text" {
  sweep
  [[ "$output" == *$'resolved-b\tT20261001-000003\t2026-12-05-T20261001-000003-closed-task.md'* ]]
  [ "$(field T20261001-000003 resolved)" = true ]
  [ "$(field T20261001-000003 resolved_at)" = 2026-12-15T00:00:00Z ]
  [ "$(field T20261001-000003 resolution)" = "Task closed in dev/JOURNAL/2026-12-05-T20261001-000003-closed-task.md — auto-resolved by retro Phase 1c (stale-by-event)" ]
}

@test "Rule A wins when both rules match (the merge time is the resolved_at)" {
  sweep
  [[ "$output" == *$'resolved-a\tT20261001-000004-pr14\t14\t2026-12-05T01:02:03Z'* ]]
  [ -z "$(grep $'^resolved-b\tT20261001-000004' <<<"$output")" ]
  [ "$(field T20261001-000004-pr14 resolved_at)" = 2026-12-05T01:02:03Z ]
}

@test "a -pr<N> key whose PR is still open falls through to Rule B" {
  touch "$JD/2026-12-06-T20261001-000002-open-pr-task.md"
  sweep
  [[ "$output" == *$'resolved-b\tT20261001-000002-pr12\t2026-12-06-T20261001-000002-open-pr-task.md'* ]]
}

@test "entries older than 14 days with neither rule are surfaced, not resolved" {
  sweep
  [[ "$output" == *$'surfaced\tT20260407-594056\t25\tdecision\t2026-11-20T08:00:00Z\tpick branching model'* ]]
  [ "$(field T20260407-594056 resolved)" = false ]
  [[ "$output" != *T20261201-000006* ]]
}

@test "the cutoff is exactly 14 days before now" {
  jq '."T20261201-000006".sent_at = "2026-12-01T00:00:01Z" | ."T20261001-000002-pr12".sent_at = "2026-11-30T23:59:59Z"' "$TF" > "$TF.n" && mv "$TF.n" "$TF"
  sweep
  [ -z "$(grep $'^surfaced\tT20261201-000006\t' <<<"$output")" ]
  grep -q $'^surfaced\tT20261001-000002-pr12\t15\t' <<<"$output"
}

@test "the counts line carries the three counters" {
  sweep
  [ "${lines[-1]}" = $'counts\tauto_resolved_a=2\tauto_resolved_b=1\tstale_surfaced=1' ]
}

@test "already resolved entries are never touched or reported" {
  sweep
  [ "$(field T20261001-000007-pr17 resolved_at)" = 2026-11-02T00:00:00Z ]
  [ "$(field T20261001-000007-pr17 resolution)" = null ]
  [[ "$output" != *T20261001-000007* ]]
  ! grep -q "pr view 17" "$FAKE_GH_LOG"
}

@test "only keys matching T<digits>-<digits>-pr<N> call gh" {
  sweep
  [ "$(grep -c '^pr view' "$FAKE_GH_LOG")" -eq 3 ]
  ! grep -q 'pr view 3\b' "$FAKE_GH_LOG"
}

@test "a gh failure warns, skips Rule A for that entry and falls through" {
  touch "$JD/2026-12-02-T20261001-000001-merged-task.md"
  FAKE_GH_FAIL='^pr view 11 ' sweep
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rule A skipped for T20261001-000001-pr11"* ]]
  [[ "$output" == *$'resolved-b\tT20261001-000001-pr11\t2026-12-02-T20261001-000001-merged-task.md'* ]]
  [[ "${lines[-1]}" == *auto_resolved_a=1*auto_resolved_b=2* ]]
}

@test "a second run is a no-op for what the first resolved" {
  sweep
  sweep
  [ "${lines[-1]}" = $'counts\tauto_resolved_a=0\tauto_resolved_b=0\tstale_surfaced=1' ]
}

@test "a missing or empty threads file prints zero counts" {
  rm "$TF"
  sweep
  [ "$status" -eq 0 ]
  [ "$output" = $'counts\tauto_resolved_a=0\tauto_resolved_b=0\tstale_surfaced=0' ]
}

@test "a malformed threads file exits 4 and is left untouched" {
  echo '[1,2' > "$TF"
  sweep
  [ "$status" -eq 4 ]
  [ "$(cat "$TF")" = '[1,2' ]
}

@test "unknown arguments exit 2" {
  run bash "$S" --bogus
  [ "$status" -eq 2 ]
}

@test "THREADS_FILE is honoured when --threads-file is absent" {
  THREADS_FILE="$TF" run bash "$S" --journal-dir "$JD"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'resolved-a\tT20261001-000001-pr11\t11\t'* ]]
  [ "$(field T20261001-000001-pr11 resolved)" = true ]
}

@test "a resolve that fails warns, is not counted and leaves the entry unresolved" {
  # th_store cannot write its temp file into a read-only directory (skipped as root, where chmod does not bind)
  [ "$(id -u)" -ne 0 ] || skip "root ignores directory permissions"
  chmod a-w "$BATS_TEST_TMPDIR"
  sweep
  chmod u+w "$BATS_TEST_TMPDIR"
  [[ "$output" == *"could not resolve T20261001-000001-pr11"* ]]
  [ -z "$(grep '^resolved-' <<<"$output")" ]
  [[ "${lines[-1]}" == *auto_resolved_a=0*auto_resolved_b=0* ]]
  [ "$(field T20261001-000001-pr11 resolved)" = false ]
}

@test "a zero-byte threads file prints zero counts" {
  : > "$TF"
  sweep
  [ "$status" -eq 0 ]
  [ "$output" = $'counts\tauto_resolved_a=0\tauto_resolved_b=0\tstale_surfaced=0' ]
}

@test "an option without a value exits 2" {
  run bash "$S" --threads-file
  [ "$status" -eq 2 ]
  run bash "$S" --journal-dir
  [ "$status" -eq 2 ]
}
