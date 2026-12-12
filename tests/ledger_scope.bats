#!/usr/bin/env bats
# Tests for ledger scoping (schema 5) and reconcile safety (T20261211-186336).
# Everything runs against temp paths: CCXP_LEDGER_FILE, CCXP_SESSIONS_DIR and CCXP_PROFILE_DIR point into BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0
load test_helper
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
SESSION="$REPO_ROOT/_session/session.sh"

setup() {
  export CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_LEDGER_FILE="$CCXP_PROFILE_DIR/ccxp-ledger.json"
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions"
  export CLAUDE_CONFIG_DIR="$CCXP_PROFILE_DIR"
  unset CCXP_SESSION CCXP_LEDGER_ALL CCXP_SESSION_PID
  mkdir -p "$CCXP_PROFILE_DIR" "$BATS_TEST_TMPDIR/shop-api" "$BATS_TEST_TMPDIR/ccxp-skills"
  PIDS=()
}

teardown() {
  local p
  for p in "${PIDS[@]:-}"; do [[ -n "$p" ]] && kill "$p" 2>/dev/null || true; done
}

# reg <session-id> <repo dir name>: register a live session (a sleeping process stands in for claude)
reg() {
  sleep 300 >/dev/null 2>&1 3>&- &
  local pid=$!
  PIDS+=("$pid")
  bash "$SESSION" register --session "$1" --pid "$pid" --cwd "$BATS_TEST_TMPDIR/$2"
}

# as <session-id> <ledger args...>
as() { local s="$1"; shift; CCXP_SESSION="$s" bash "$LEDGER" "$@"; }

# Schema 4 fixture with invented rows: one shop-api-like, one ccxp-skills-like, one unscoped (legacy).
schema4_fixture() {
  cat > "$CCXP_LEDGER_FILE" <<'EOF'
{"schema":4,"updated_at":"2026-12-10T10:00:00Z","next_job":8,"lifetime_jobs":7,
 "running":[{"job":5,"title":"legacy job","context":"/c/r5.md","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"09:00"}],
 "next":[{"ref":"n1","text":"legacy item","context":"/c/n1.md","added_at":"2026-12-09T10:00:00Z"}],
 "done":[{"ref":"n9","text":"old done","context":"/c/n9.md","closed_at":"2026-12-08T10:00:00Z"}],
 "parked":[{"id":"k2","context":"/c/k2.md"}],
 "threads":[],"aliases":{"n3":"gone"},"ref_counters":{"n":9,"s":1,"k":2}}
EOF
  cp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/fixture4.json"
}

@test "schema 4 file migrates on the first scoped write: every row, counter and alias survives, one .bak copy" {
  schema4_fixture
  reg A shop-api
  as A next add "shop item" --context /c/n10-shop.md >/dev/null
  run jq -c '{schema, r: (.running | map(.job)), n: (.next | map(.ref)), d: (.done | map(.ref)), k: (.parked | map(.id)), a: .aliases, c: .ref_counters, lj: .lifetime_jobs}' "$CCXP_LEDGER_FILE"
  [ "$output" = '{"schema":5,"r":[5],"n":["n1","n10"],"d":["n9"],"k":["k2"],"a":{"n3":"gone"},"c":{"n":10,"s":1,"k":2},"lj":7}' ]
  # the legacy rows were not touched: no repo field appeared on them
  [ "$(jq -c '.next[0]' "$CCXP_LEDGER_FILE")" = '{"ref":"n1","text":"legacy item","context":"/c/n1.md","added_at":"2026-12-09T10:00:00Z"}' ]
  [ "$(jq -r '.next[1].repo' "$CCXP_LEDGER_FILE")" = "shop-api" ]
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "1" ]
  [ "$(jq -c . "$(ls "$CCXP_LEDGER_FILE".bak-*)")" = "$(jq -c . "$BATS_TEST_TMPDIR/fixture4.json")" ]
  # a second write onto the schema 5 file makes no new backup
  as A next add "another" --context /c/n11-x.md >/dev/null
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "1" ]
}

@test "without a registry the file stays schema 4 with no repo or session field, and no .bak appears" {
  schema4_fixture
  CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/empty-sessions" bash "$LEDGER" next add "plain" --context /c/n10-plain.md >/dev/null
  CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/empty-sessions" bash "$LEDGER" start 8 "job" --context /c/r8.md >/dev/null
  [ "$(jq .schema "$CCXP_LEDGER_FILE")" = "4" ]
  [ "$(jq '[.. | objects | select(has("repo") or has("session"))] | length' "$CCXP_LEDGER_FILE")" = "0" ]
  run compgen -G "$CCXP_LEDGER_FILE.bak-*"
  [ "$status" -ne 0 ]
}

@test "writes stamp repo (all rows) and session plus label (running rows)" {
  reg A shop-api
  as A job next >/dev/null
  as A start 1 "shop job" --context /c/r1.md >/dev/null
  as A next add "shop item" --context /c/n1-shop.md >/dev/null
  as A park k1 --context /c/k1.md >/dev/null
  as A thread add shop-t --title "Shop thread" --context /c/t.md >/dev/null
  run jq -c '[.running[0].session, .running[0].session_label, .running[0].repo, .next[0].repo, .parked[0].repo, .threads[0].repo]' "$CCXP_LEDGER_FILE"
  [ "$output" = '["A","shop-api","shop-api","shop-api","shop-api","shop-api"]' ]
  [ "$(jq .schema "$CCXP_LEDGER_FILE")" = "5" ]
  # a session field never appears on next, done, parked or threads
  [ "$(jq '[.next[], .parked[], .threads[] | select(has("session"))] | length' "$CCXP_LEDGER_FILE")" = "0" ]
}

@test "reconcile: session A's rows are not reported to session B, even when B's alive list is empty" {
  reg A shop-api
  reg B ccxp-skills
  as A start 11 "A job one" --context /c/r11.md >/dev/null
  as A start 12 "A job two" --context /c/r12.md >/dev/null
  run --separate-stderr as B reconcile --alive - </dev/null
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [[ "$stderr" == *"2 running row(s) belong to other sessions"* ]]
  # A itself sees them dead when its alive list is empty
  run as A reconcile --alive - </dev/null
  [ "$(printf '%s\n' "$output" | cut -f1 | tr '\n' ' ')" = "11 12 " ]
  # and not when they are alive
  run as A reconcile --alive 11,12
  [ -z "$output" ]
}

@test "reconcile: B reports its own rows only; A's live rows are skipped and counted" {
  reg A shop-api
  reg B ccxp-skills
  as A start 11 "A job" --context /c/r11.md >/dev/null
  as B start 12 "B job" --context /c/r12.md >/dev/null
  run --separate-stderr as B reconcile --alive - </dev/null
  [ "$(cut -f1 <<<"$output")" = "12" ]
  [[ "$stderr" == *"1 running row(s) belong to other sessions"*"r11"* ]]
}

@test "reconcile: legacy rows without a session are reported only while no other session is live" {
  schema4_fixture
  reg A shop-api
  run as A reconcile --alive - </dev/null
  [ "$(cut -f1 <<<"$output")" = "5" ]
  reg B ccxp-skills
  run --separate-stderr as A reconcile --alive - </dev/null
  [ -z "$output" ]
  [[ "$stderr" == *"not touched: r5"* ]]
}

@test "reconcile: rows of a dead session are adopted by a session on the same repo, not by another repo" {
  reg A shop-api
  as A start 11 "orphan job" --context /c/r11.md >/dev/null
  # A ends: its record stays but the process is gone
  kill "${PIDS[0]}"; wait "${PIDS[0]}" 2>/dev/null || true
  reg B ccxp-skills
  run --separate-stderr as B reconcile --alive - </dev/null
  [ -z "$output" ]
  reg C shop-api
  run as C reconcile --alive - </dev/null
  [ "$(cut -f1 <<<"$output")" = "11" ]
}

@test "reconcile: no registry or an unresolved caller keeps today's output" {
  bash "$LEDGER" start 11 "plain" --context /c/r11.md
  run --separate-stderr env CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/none" bash "$LEDGER" reconcile --alive - </dev/null
  [ "$(cut -f1 <<<"$output")" = "11" ]
  [ -z "$stderr" ]
  # registry exists, caller not resolvable (no env, no ancestry hit, cwd repo has no live session)
  reg A shop-api
  reg B ccxp-skills
  run --separate-stderr bash -c "cd '$BATS_TEST_TMPDIR' && bash '$LEDGER' reconcile --alive - </dev/null"
  [ "$(cut -f1 <<<"$output")" = "11" ]
}

@test "views: reply, render, show and check list this repo plus unscoped rows once two sessions are live" {
  schema4_fixture
  reg A shop-api
  reg B ccxp-skills
  as A next add "shop item" --context /c/n10-shop.md >/dev/null
  as B next add "skills item" --context /c/n11-skills.md >/dev/null
  as A park k3 --context /c/k3.md >/dev/null
  run as A show
  [ "$(jq -c '.next | map(.ref)' <<<"$output")" = '["n1","n10"]' ]
  [ "$(jq -c '.parked | map(.id)' <<<"$output")" = '["k2","k3"]' ]
  run as B show
  [ "$(jq -c '.next | map(.ref)' <<<"$output")" = '["n1","n11"]' ]
  [ "$(jq -c '.parked | map(.id)' <<<"$output")" = '["k2"]' ]
  run as B reply
  [[ "$output" == *"n11 skills item"* && "$output" == *"n1 legacy item"* && "$output" != *"n10"* && "$output" != *"k3"* ]]
  run as B render
  [[ "$output" == *"n11"* && "$output" != *"n10"* ]]
  # check: B's reply passes against B's view; A's item is not MISSING
  as B reply > "$BATS_TEST_TMPDIR/b-reply.txt"
  run as B check "$BATS_TEST_TMPDIR/b-reply.txt"
  [ "$status" -eq 0 ]
  # --all and CCXP_LEDGER_ALL show everything
  run as B show --all
  [ "$(jq -c '.next | map(.ref)' <<<"$output")" = '["n1","n10","n11"]' ]
  run env CCXP_LEDGER_ALL=1 CCXP_SESSION=B bash "$LEDGER" show --brief
  [ "$output" = "running=1 parked=2 next=3" ] || [[ "$output" == running=*next=3* ]]
  # the markdown view and the JSON file keep every row
  [ "$(jq '.next | length' "$CCXP_LEDGER_FILE")" = "3" ]
  grep -q "n10" "${CCXP_LEDGER_FILE%.json}.md"
}

@test "views: one live session sees the whole ledger, rows of other repos included" {
  reg A shop-api
  as A next add "shop item" --context /c/n1-shop.md >/dev/null
  reg B ccxp-skills
  as B next add "skills item" --context /c/n2-skills.md >/dev/null
  kill "${PIDS[1]}"; wait "${PIDS[1]}" 2>/dev/null || true
  run as A show
  [ "$(jq -c '.next | map(.ref)' <<<"$output")" = '["n1","n2"]' ]
}

@test "single session without a registry: reply, render and show are what they were (no repo or session keys, schema 4)" {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-registry"
  bash "$LEDGER" start 3 "job three" --context /c/r3.md --started-at 10:15
  bash "$LEDGER" next add "item" --context /c/n1-item.md >/dev/null
  bash "$LEDGER" park k1 --context /c/k1.md --title "Parked one" >/dev/null
  run bash "$LEDGER" show
  [ "$(jq -c 'del(.updated_at)' <<<"$output")" = '{"schema":4,"lifetime_jobs":3,"running":[{"job":3,"title":"job three","context":"/c/r3.md","prompt":"","sha":"","started_on":"'"$(date +%F)"'","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:15"}],"next":[{"ref":"n1","text":"item","context":"/c/n1-item.md","added_at":"'"$(jq -r '.next[0].added_at' "$CCXP_LEDGER_FILE")"'"}],"done":[],"parked":[{"id":"k1","context":"/c/k1.md","title":"Parked one"}],"threads":[],"aliases":{},"ref_counters":{"n":1,"s":0,"k":1},"next_job":4}' ]
  run bash "$LEDGER" reply
  [[ "$output" == "Running:
r3 [10:15] job three
  file:///c/r3.md

Next:
n1 item
  file:///c/n1-item.md

Parked:
k1 Parked one
  file:///c/k1.md

Ledger: "* ]]
  run bash "$LEDGER" render
  [[ "$output" == "Next:
**n1** item
  file:///c/n1-item.md

Running:
r3 [10:15] job three
  file:///c/r3.md

Parked:
**k1** Parked one
  file:///c/k1.md
"* ]]
}

@test "done cap is 20 per repo: a busy repo does not evict the other's history" {
  reg A shop-api
  reg B ccxp-skills
  local i
  as B next add "keep me" --context /c/n1-keep.md >/dev/null
  as B next done n1
  for i in $(seq 2 26); do
    as A next add "shop $i" --context "/c/n$i-s.md" >/dev/null
    as A next done "n$i"
  done
  run jq -c '[.done[] | .text] | {total: length, keep: (index("keep me") != null), shop: ([.[] | select(startswith("shop"))] | length)}' "$CCXP_LEDGER_FILE"
  [ "$output" = '{"total":21,"keep":true,"shop":20}' ]
  # the oldest shop rows went, the newest stayed
  [ "$(jq -r '[.done[] | select(.text | startswith("shop")) | .ref] | first' "$CCXP_LEDGER_FILE")" = "n7" ]
}

@test "done cap: an unscoped ledger still keeps the last 20 overall" {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-registry"
  local i
  for i in $(seq 1 23); do
    bash "$LEDGER" next add "t$i" --context "/c/n$i-s.md" >/dev/null
    bash "$LEDGER" next done "n$i"
  done
  [ "$(jq '.done | length' "$CCXP_LEDGER_FILE")" = "20" ]
  [ "$(jq -r '.done[0].ref' "$CCXP_LEDGER_FILE")" = "n4" ]
}

@test "an older script reads a schema 5 file, ignores the extra fields and refuses to write it" {
  git -C "$REPO_ROOT" cat-file -e 6dcaa1b:hud/scripts/ledger.sh 2>/dev/null || skip "pre-scoping commit 6dcaa1b not in this clone"
  local old="$BATS_TEST_TMPDIR/old"
  mkdir -p "$old"
  git -C "$REPO_ROOT" archive 6dcaa1b hud/scripts _session | tar -x -C "$old"
  reg A shop-api
  as A start 4 "scoped job" --context /c/r4.md >/dev/null
  as A next add "scoped item" --context /c/n1-x.md >/dev/null
  [ "$(jq .schema "$CCXP_LEDGER_FILE")" = "5" ]
  run env CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-registry" bash "$old/hud/scripts/ledger.sh" show
  [ "$status" -eq 0 ]
  [ "$(jq -c '[.running[].job, (.next[].ref)]' <<<"$output")" = '[4,"n1"]' ]
  [ "$(jq '[.. | objects | select(has("repo") or has("session"))] | length' <<<"$output")" = "0" ]
  local before; before=$(cat "$CCXP_LEDGER_FILE")
  run bash "$old/hud/scripts/ledger.sh" next add "from old" --context /c/n2-old.md
  [ "$status" -ne 0 ]
  [[ "$output" == *"newer schema"* ]]
  [ "$(cat "$CCXP_LEDGER_FILE")" = "$before" ]
}

@test "a ledger outside the profile dir is unscoped even when a registry exists (tests and move targets)" {
  reg A shop-api
  reg B ccxp-skills
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/elsewhere/ledger.json"
  unset CCXP_SESSIONS_DIR
  run env CCXP_SESSION=A bash "$LEDGER" next add "x" --context /c/n1-x.md
  [ "$status" -eq 0 ]
  [ "$(jq .schema "$CCXP_LEDGER_FILE")" = "4" ]
}

@test "resumed adopts the row for the calling session" {
  reg A shop-api
  as A start 11 "orphan job" --context /c/r11.md >/dev/null
  kill "${PIDS[0]}"; wait "${PIDS[0]}" 2>/dev/null || true
  reg C shop-api
  as C resumed 11
  [ "$(jq -r '.running[0].session' "$CCXP_LEDGER_FILE")" = "C" ]
  [ "$(jq -r '.running[0].resumed' "$CCXP_LEDGER_FILE")" = "1" ]
}

@test "reconcile: a caller that cannot be resolved still never reports a row of a live session" {
  reg A shop-api
  reg B shop-api
  as A start 11 "A job" --context /c/r11.md >/dev/null
  as B start 12 "B job" --context /c/r12.md >/dev/null
  bash "$LEDGER" start 13 "legacy job" --context /c/r13.md >/dev/null
  run --separate-stderr bash -c "cd '$BATS_TEST_TMPDIR' && bash '$LEDGER' reconcile --alive - </dev/null"
  [ "$status" -eq 0 ]
  [ "$(cut -f1 <<<"$output")" = "13" ]
  [[ "$stderr" == *"2 running row(s)"* ]]
}

@test "move --to-ledger keeps the repo on the done row and the per-repo cap" {
  reg A shop-api
  as A next add "mover" --context /c/n1-mover.md >/dev/null
  as A move n1 --to-ledger "$BATS_TEST_TMPDIR/other/ledger.json" >/dev/null
  [ "$(jq -r '.done[0].repo' "$CCXP_LEDGER_FILE")" = "shop-api" ]
}

# --- reply and thread filters (T20261211-246068) ---

two_repos() {
  reg A shop-api
  reg B ccxp-skills
  as A next add "shop item" --context /c/n1-shop.md >/dev/null
  as A next add "shop item two" --context /c/n2-shop.md >/dev/null
  as B next add "skills item" --context /c/n3-skills.md >/dev/null
  CCXP_SESSION=A bash "$LEDGER" start 7 "shop job" --context /c/r7.md --started-at 10:00 >/dev/null
}

@test "filters: default reply for two live sessions shows this repo and the footer, Ledger line stays last" {
  two_repos
  run as B reply
  [[ "$output" == *"n3 skills item"* && "$output" != *"shop item"* ]]
  [[ "$output" == *"+3 in other sessions (shop-api: 2 next, 1 running)"* ]]
  [[ "${lines[${#lines[@]}-1]}" == "Ledger: "* ]]
  run as B render
  [[ "$output" == *"+3 in other sessions (shop-api: 2 next, 1 running)"* ]]
  [[ "${lines[${#lines[@]}-1]}" == "Ledger: "* ]]
}

@test "filters: --all and CCXP_LEDGER_ALL show everything with no footer" {
  two_repos
  run as B reply --all
  [[ "$output" == *"shop item"* && "$output" == *"skills item"* && "$output" != *"in other sessions"* ]]
  run env CCXP_LEDGER_ALL=1 CCXP_SESSION=B bash "$LEDGER" reply
  [[ "$output" == *"shop item"* && "$output" != *"in other sessions"* ]]
}

@test "filters: --repo shows that repo (name or last path part) with a footer for the rest" {
  two_repos
  run as B reply --repo shop-api
  [[ "$output" == *"shop item two"* && "$output" != *"skills item"* ]]
  [[ "$output" == *"+1 in other sessions (ccxp-skills: 1 next)"* ]]
  # explicit --repo wins over CCXP_LEDGER_ALL in the environment
  run env CCXP_LEDGER_ALL=1 CCXP_SESSION=B bash "$LEDGER" reply --repo shop-api
  [[ "$output" != *"skills item"* ]]
  run as B show --repo shop-api
  [ "$(jq -c '.next | map(.ref)' <<<"$output")" = '["n1","n2"]' ]
}

@test "filters: --mine filters with one live session too; footer counts the other repo" {
  reg A shop-api
  as A next add "shop item" --context /c/n1-shop.md >/dev/null
  # a legacy row of another repo, written without a registry
  jq '.next += [{"ref":"n9","text":"other repo item","context":"/c/n9.md","added_at":"2026-12-09T10:00:00Z","repo":"billing"}]' "$CCXP_LEDGER_FILE" > "$BATS_TEST_TMPDIR/l.json" && mv "$BATS_TEST_TMPDIR/l.json" "$CCXP_LEDGER_FILE"
  run as A reply
  [[ "$output" == *"other repo item"* && "$output" != *"in other sessions"* ]]
  run as A reply --mine
  [[ "$output" != *"other repo item"* && "$output" == *"+1 in other sessions (billing: 1 next)"* ]]
}

@test "filters: conflicting or malformed flags exit 2" {
  two_repos
  run as B reply --all --repo shop-api
  [ "$status" -eq 2 ]
  run as B reply --repo
  [ "$status" -eq 2 ]
  run as B thread list --all --mine
  [ "$status" -eq 2 ]
}

@test "filters: thread list is scoped; thread default counts waiting threads in scope (one per repo is not exit 3)" {
  reg A shop-api
  reg B ccxp-skills
  as A thread add shop-t --title "shop thread" --question "shop q?" >/dev/null
  as B thread add skills-t --title "skills thread" --question "skills q?" >/dev/null
  as B thread add cross-t --title "cross thread" >/dev/null
  jq '(.threads[] | select(.slug == "cross-t")) |= del(.repo)' "$CCXP_LEDGER_FILE" > "$BATS_TEST_TMPDIR/l.json" && mv "$BATS_TEST_TMPDIR/l.json" "$CCXP_LEDGER_FILE"
  run as A thread default
  [ "$status" -eq 0 ]; [ "$output" = "shop-t" ]
  run as B thread default
  [ "$status" -eq 0 ]; [ "$output" = "skills-t" ]
  run as B thread default --all
  [ "$status" -eq 3 ]
  run as B thread list
  [[ "$output" == *"skills-t"* && "$output" == *"cross-t"* && "$output" != *"shop-t"* ]]
  run as B thread list --all
  [[ "$output" == *"shop-t"* ]]
  run as B thread list --repo shop-api --json
  [ "$(jq -r 'map(.slug) | join(",")' <<<"$output")" = "shop-t,cross-t" ]
  run as B reply
  [[ "$output" == *"+1 in other sessions (shop-api: 1 thread)"* ]]
}

@test "filters: one live session or no registry prints no footer and the same exit codes" {
  reg A shop-api
  as A thread add alpha-t --title "one" --question "q?" >/dev/null
  as A thread add beta-t --title "two" --question "q2?" >/dev/null
  run as A reply
  [[ "$output" != *"in other sessions"* ]]
  run as A thread default
  [ "$status" -eq 3 ]
}

# --- scope-migrate and scope (T20261211-777743) ---------------------------------------------------------------------
# Invented repos: shop-api (slug acme/shop-api) and ccxp-skills (no slug), registered in $CCXP_PROFILE_DIR/ccxp-repos.json.

migrate_fixture() {
  local shop="$BATS_TEST_TMPDIR/shop-api" skills="$BATS_TEST_TMPDIR/ccxp-skills" c="$BATS_TEST_TMPDIR/ctx"
  mkdir -p "$shop/dev/TODO" "$skills/dev/JOURNAL" "$c"
  : > "$shop/dev/TODO/T20261201-111111-cart.md"
  : > "$skills/dev/JOURNAL/2026-12-02-T20261202-222222-lint.md"
  jq -n --arg a "$shop" --arg b "$skills" '{repos: [{path: $a, name: "shop-api", slug: "acme/shop-api"}, {path: $b, name: "ccxp-skills"}], roots: []}' > "$CCXP_PROFILE_DIR/ccxp-repos.json"
  # n1: first file:// line names a file in shop-api (percent-encoded space)
  printf 'Source task\nfile://%s/dev/TODO/a%%20b.md\n' "$shop" > "$c/n1-x.md"
  # n2: no file:// line; the file name carries a task id found in ccxp-skills' JOURNAL
  printf 'no link here\n' > "$c/n2-r3-t20261202-222222-lint.md"
  # n3: nothing to go on
  printf 'plain\n' > "$c/n3-misc.md"
  # n4 (done): file name task id found in two repos -> ambiguous
  : > "$skills/dev/JOURNAL/2026-12-03-T20261203-333333-dup.md"; : > "$shop/dev/TODO/T20261203-333333-dup.md"
  printf 'x\n' > "$c/n4-t20261203-333333-dup.md"
  # r5 running with a context under shop-api's file:// ; k2 parked already scoped; thread with briefing
  printf 'file://%s/README.md\n' "$shop" > "$c/r5.md"
  printf 'file://%s/dev/x.md\n' "$skills" > "$c/brief.md"
  cat > "$CCXP_LEDGER_FILE" <<EOT
{"schema":4,"updated_at":"2026-12-10T10:00:00Z","next_job":8,"lifetime_jobs":7,"zz_unknown":{"keep":true},
 "running":[{"job":5,"title":"legacy job","context":"$c/r5.md","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"09:00"}],
 "next":[{"ref":"n1","text":"one","context":"$c/n1-x.md","added_at":"2026-12-09T10:00:00Z"},
         {"ref":"n2","text":"two","context":"$c/n2-r3-t20261202-222222-lint.md","added_at":"2026-12-09T10:00:00Z"},
         {"ref":"n3","text":"three","context":"$c/n3-misc.md","added_at":"2026-12-09T10:00:00Z"}],
 "done":[{"ref":"n4","text":"four","context":"$c/n4-t20261203-333333-dup.md","closed_at":"2026-12-08T10:00:00Z"}],
 "parked":[{"id":"k2","context":"$c/n3-misc.md","repo":"already/set"}],
 "threads":[{"slug":"cart","title":"Cart","state":"open","briefing":"$c/brief.md"}],
 "aliases":{"n9":"cart"},"ref_counters":{"n":9,"s":1,"k":2}}
EOT
  cp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
}

@test "scope-migrate: default is a dry run that writes nothing and lists what it would do" {
  migrate_fixture
  run bash "$LEDGER" scope-migrate
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry run"* && "$output" == *"would set repo on 4 row(s)"* ]]
  [[ "$output" == *"next n1 -> acme/shop-api (context file:// line)"* ]]
  [[ "$output" == *"next n2 -> ccxp-skills (task t20261202-222222 in dev/TODO or dev/JOURNAL)"* ]] || { echo "$output"; false; }
  [[ "$output" == *"running r5 -> acme/shop-api"* ]]
  [[ "$output" == *"threads cart -> ccxp-skills"* ]]
  [[ "$output" == *"unattributed: 2 row(s)"* && "$output" == *"next n3:"* && "$output" == *"done n4: task t20261203-333333 exists in several repos"* ]]
  cmp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
  run bash "$LEDGER" scope-migrate --dry-run
  [ "$status" -eq 0 ]
  cmp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
  [ -z "$(ls "$CCXP_LEDGER_FILE".bak-* 2>/dev/null)" ]
}

@test "scope-migrate --apply: adds repo only, one backup, nothing else changes, second run changes nothing" {
  migrate_fixture
  run bash "$LEDGER" scope-migrate --apply
  [ "$status" -eq 0 ]
  [[ "$output" == *"set repo on 4 row(s)"* ]]
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "1" ]
  cmp "$(ls "$CCXP_LEDGER_FILE".bak-*)" "$BATS_TEST_TMPDIR/before.json"
  # same file once repo and schema are removed again: nothing was dropped or rewritten
  [ "$(jq -S 'del(.. | .repo?) | del(.schema)' "$CCXP_LEDGER_FILE")" = "$(jq -S 'del(.. | .repo?) | del(.schema)' "$BATS_TEST_TMPDIR/before.json")" ]
  [ "$(jq -r '.schema' "$CCXP_LEDGER_FILE")" = "5" ]
  [ "$(jq -r '.zz_unknown.keep' "$CCXP_LEDGER_FILE")" = "true" ]
  [ "$(jq -r '[.running[0].repo, .next[0].repo, .next[1].repo, .next[2].repo // "-", .done[0].repo // "-", .parked[0].repo, .threads[0].repo] | join(",")' "$CCXP_LEDGER_FILE")" \
    = "acme/shop-api,acme/shop-api,ccxp-skills,-,-,already/set,ccxp-skills" ]
  # idempotent: the second run reports nothing to change, writes no new backup and leaves the file as is
  cp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/after1.json"
  run bash "$LEDGER" scope-migrate --apply
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to change"* ]]
  cmp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/after1.json"
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "1" ]
}

@test "scope-migrate: rollback by restoring the .bak gives back the exact original file" {
  migrate_fixture
  bash "$LEDGER" scope-migrate --apply >/dev/null
  ! cmp -s "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
  cp -p "$(ls "$CCXP_LEDGER_FILE".bak-*)" "$CCXP_LEDGER_FILE"
  cmp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
}

@test "scope-migrate: no registry attributes nothing, writes nothing; bad flag is a usage error; missing ledger is refused" {
  migrate_fixture
  unlink "$CCXP_PROFILE_DIR/ccxp-repos.json"
  run bash "$LEDGER" scope-migrate --apply
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to change"* ]]
  cmp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/before.json"
  run bash "$LEDGER" scope-migrate --bogus
  [ "$status" -eq 2 ]
  unlink "$CCXP_LEDGER_FILE"
  run bash "$LEDGER" scope-migrate --apply
  [ "$status" -eq 1 ]
}

@test "scope <ref> <repo>: assigns one row by hand (backup first), rejects unknown refs and bad names" {
  migrate_fixture
  run bash "$LEDGER" scope n3 shop-api
  [ "$status" -eq 0 ]
  [ "$(jq -r '.next[2].repo' "$CCXP_LEDGER_FILE")" = "shop-api" ]
  cmp "$(ls "$CCXP_LEDGER_FILE".bak-*)" "$BATS_TEST_TMPDIR/before.json"
  run bash "$LEDGER" scope n4 ccxp-skills
  [ "$status" -eq 0 ]
  [ "$(jq -r '.done[0].repo' "$CCXP_LEDGER_FILE")" = "ccxp-skills" ]
  run bash "$LEDGER" scope r5 acme/shop-api
  [ "$status" -eq 0 ]
  [ "$(jq -r '.running[0].repo' "$CCXP_LEDGER_FILE")" = "acme/shop-api" ]
  run bash "$LEDGER" scope n99 shop-api
  [ "$status" -eq 1 ]
  run bash "$LEDGER" scope n3 "bad name"
  [ "$status" -eq 2 ]
  run bash "$LEDGER" scope n3
  [ "$status" -eq 2 ]
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "1" ]
}

@test "scope: overwriting a repo that is already set on a schema 5 file makes its own backup; the raw edit stays compact" {
  migrate_fixture
  bash "$LEDGER" scope-migrate --apply >/dev/null
  [ "$(wc -l < "$CCXP_LEDGER_FILE" | tr -d ' ')" -le 1 ] || [ "$(jq -c . "$CCXP_LEDGER_FILE" | wc -c)" -le "$(wc -c < "$CCXP_LEDGER_FILE")" ]
  cp "$CCXP_LEDGER_FILE" "$BATS_TEST_TMPDIR/s5.json"
  sleep 1
  run bash "$LEDGER" scope n1 other/repo
  [ "$status" -eq 0 ]
  [ "$(jq -r '.next[0].repo' "$CCXP_LEDGER_FILE")" = "other/repo" ]
  [ "$(ls "$CCXP_LEDGER_FILE".bak-* | wc -l | tr -d ' ')" = "2" ]
  cmp "$(ls -t "$CCXP_LEDGER_FILE".bak-* | head -1)" "$BATS_TEST_TMPDIR/s5.json"
}
