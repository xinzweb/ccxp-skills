#!/usr/bin/env bats
# _session/migrate-isolation.sh via session.sh migrate-isolation (T20261212-295227). Scratch dirs only: every path below lives
# under $BATS_TEST_TMPDIR; nothing reads or writes a real profile.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_SESSIONS_DIR="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  export CCXP_LEDGER_FILE="$CLAUDE_CONFIG_DIR/ccxp-ledger.json" CCXP_REPOS_FILE="$CLAUDE_CONFIG_DIR/ccxp-repos.json"
  unset CCXP_SESSION CCXP_DECISIONS_FILE CCXP_MIGRATE_ANCHORS
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR/ccxp-context"
  S="$REPO_ROOT/_session/session.sh"; L="$REPO_ROOT/hud/scripts/ledger.sh"
  SD="$CCXP_SESSIONS_DIR"; WS="$BATS_TEST_TMPDIR/ws"
  mkdir -p "$WS/alpha/dev/TODO" "$WS/beta/dev/TODO" "$WS/alpha/tools"
  : > "$WS/alpha/dev/TODO/T20261201-000001-alpha-task.md"
  : > "$WS/beta/dev/TODO/T20261202-000002-beta-task.md"
  : > "$WS/alpha/tools/alpha-only.sh"
  jq -n --arg a "$WS/alpha" --arg b "$WS/beta" \
    '{repos: [{path: $a, name: "alpha", slug: "acme/alpha"}, {path: $b, name: "beta", slug: "acme/beta"}]}' > "$CCXP_REPOS_FILE"
  # context files: one in stored form (d82), one naming beta, one naming both repos
  echo "see $WS/beta/dev/TODO/x.md for the plan" > "$CLAUDE_CONFIG_DIR/ccxp-context/beta-ctx.md"
  echo "alpha and beta both" > "$CLAUDE_CONFIG_DIR/ccxp-context/both.md"
  echo "https://github.com/acme/beta/pull/7" > "$CLAUDE_CONFIG_DIR/ccxp-context/pr.md"
  cat > "$CCXP_LEDGER_FILE" <<'J'
{"schema":5,"updated_at":"2026-12-12T00:00:00Z","lifetime_jobs":9,
 "running":[
  {"job":3,"title":"alpha job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:00","repo":"acme/alpha","session":"s-old","session_label":"alpha"},
  {"job":4,"title":"unscoped job","context":"${CLAUDE_CONFIG_DIR}/ccxp-context/beta-ctx.md","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:05"},
  {"job":5,"title":"mystery job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:10"},
  {"job":9,"title":"threaded job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"beta-thread","resumed":0,"started_at":"10:20"}],
 "next":[
  {"ref":"n1","text":"do T20261201-000001 soon","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n2","text":"retro across alpha and beta","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n3","text":"cut the release","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n4","text":"review the pull request","context":"${CLAUDE_CONFIG_DIR}/ccxp-context/pr.md","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n5","text":"check tools/alpha-only.sh","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n6","text":"decide","context":"${CLAUDE_CONFIG_DIR}/ccxp-context/both.md","added_at":"2026-12-01T00:00:00Z"}],
 "done":[{"ref":"n0","text":"old thing","context":"","closed_at":"2026-11-01T00:00:00Z","repo":"beta"}],
 "parked":[{"id":"k2","context":"","title":"beta parked T20261202-000002"}],
 "threads":[{"slug":"beta-thread","title":"beta thread","state":"open","question":"","question_ref":"","question_at":"",
   "links":{"tasks":["T20261202-000002"],"prs":[],"jobs":[9],"decisions":[]},"briefing":"","created_at":"","updated_at":""}],
 "aliases":{"s1":"beta-thread"},
 "ref_counters":{"n":6,"s":1,"k":2}}
J
  chmod 600 "$CCXP_LEDGER_FILE"
  echo '# CCXP ledger (rendered)' > "${CCXP_LEDGER_FILE%.json}.md"
  ORIG_SUM="$(cksum < "$CCXP_LEDGER_FILE")"; ORIG_MD_SUM="$(cksum < "${CCXP_LEDGER_FILE%.json}.md")"
}

mig() { bash "$S" migrate-isolation "$@"; }

# fill every unplaced answer: r5 -> beta, n2 -> skip, n3 -> alpha, n6 -> beta
answer() {
  sed -i.orig -E \
    -e 's/(\[running:5\].*slot:).*/\1 beta/' -e 's/(\[next:n2\].*slot:).*/\1 skip/' \
    -e 's/(\[next:n3\].*slot:).*/\1 alpha/' -e 's/(\[next:n6\].*slot:).*/\1 beta/' "$SD/migration-review.md"
}

@test "dry run: classifies by content, writes only the review list, leaves the ledger and profile untouched" {
  run mig --dry-run
  [ "$status" -eq 0 ]
  [ "$(cksum < "$CCXP_LEDGER_FILE")" = "$ORIG_SUM" ]
  [ ! -e "$SD/.isolation" ]
  [ ! -d "$SD/alpha" ] && [ ! -d "$SD/beta" ]
  [ "$(ls -A "$SD")" = migration-review.md ]
  # placed: repo field, task id in a registered repo, context path, PR url slug, thread inherit, repo-only file path
  grep -Eq '^running +r3 +alpha +high' <<<"$output"
  grep -Eq '^next +n1 +alpha ' <<<"$output"
  grep -Eq '^running +r4 +beta ' <<<"$output"
  grep -Eq '^next +n4 +beta ' <<<"$output"
  grep -Eq '^running +r9 +beta ' <<<"$output"
  grep -Eq '^next +n5 +alpha ' <<<"$output"
  grep -Eq '^parked +k2 +beta ' <<<"$output"
  grep -Eq '^done +n0 +beta +high' <<<"$output"
  grep -Eq '^thread +beta-thread +beta ' <<<"$output"
  # unplaced: no evidence, two repos, and two repos through a context file
  grep -Eq '^running +r5 +UNPLACED' <<<"$output"
  grep -Eq '^next +n2 +UNPLACED' <<<"$output"
  grep -Eq '^next +n3 +UNPLACED' <<<"$output"
  grep -Eq '^next +n6 +UNPLACED' <<<"$output"
  grep -q '^- \[running:5\] ' "$SD/migration-review.md"
  grep -q '^- \[next:n2\] .*conflict' "$SD/migration-review.md"
  ! grep -q 'next:n1\]' "$SD/migration-review.md"
}

@test "dry run keeps answers already typed into the review list" {
  mig --dry-run >/dev/null 2>&1
  answer
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[running:5\] .*slot: beta$' "$SD/migration-review.md"
  grep -q '^- \[next:n2\] .*slot: skip$' "$SD/migration-review.md"
}

@test "apply refuses while an unplaced row has no answer; nothing is written" {
  run mig --apply
  [ "$status" -eq 3 ]
  [[ "$output" == *"no answer"* ]]
  [ ! -e "$SD/.isolation" ]
  [ ! -d "$SD/alpha" ] && [ ! -d "$SD/beta" ]
  [ "$(cksum < "$CCXP_LEDGER_FILE")" = "$ORIG_SUM" ]
  [ -f "$SD/migration-review.md" ]
}

@test "apply refuses a bad answer" {
  mig --dry-run >/dev/null 2>&1
  sed -i.orig -E 's/(\[running:5\].*slot:).*/\1 not a label!/' "$SD/migration-review.md"
  run mig --apply
  [ "$status" -eq 3 ]
  [ ! -e "$SD/.isolation" ]
}

@test "apply: backup, slots, keeper keeps refs and counters, others renumber with aliases, flag, old ledger renamed" {
  mig --dry-run >/dev/null 2>&1; answer
  run mig --apply
  [ "$status" -eq 0 ]
  # backup is byte-identical to the original
  b="$(ls "$CLAUDE_CONFIG_DIR"/ccxp-ledger.json.bak-* | head -1)"; [ "$(cksum < "$b")" = "$ORIG_SUM" ]
  # flag written, complete, records the renames
  [ -f "$SD/.isolation" ]; [ "$(jq -r .complete "$SD/.isolation")" = true ]
  # old ledger renamed (never deleted), nothing at the legacy path
  [ ! -e "$CCXP_LEDGER_FILE" ]; ls "$CLAUDE_CONFIG_DIR"/ccxp-ledger.json.migrated-* >/dev/null
  # beta holds the most rows (8 against 4): its refs and counters are unchanged, the session stamps are gone
  B="$SD/beta/ledger.json"
  [ "$(jq -r '[.running[].job] | sort | join(",")' "$B")" = 4,5,9 ]
  [ "$(jq -r '[.next[].ref] | sort | join(",")' "$B")" = n4,n6 ]
  [ "$(jq -r '.parked[0].id' "$B")" = k2 ]
  [ "$(jq -r '.lifetime_jobs' "$B")" = 9 ]; [ "$(jq -r '.ref_counters | [.n, .s, .k] | join(",")' "$B")" = 6,1,2 ]
  [ "$(jq -r '.running[] | select(.title == "threaded job") | .thread' "$B")" = beta-thread ]
  [ "$(jq -r '.threads[0].links.jobs | join(",")' "$B")" = 9 ]
  [ "$(jq -r '.aliases.s1' "$B")" = beta-thread ]
  # alpha starts at 1: old refs go into the rows' aliases; no stamp of the old session survives
  A="$SD/alpha/ledger.json"
  [ "$(jq -r '[.running[].job] | join(",")' "$A")" = 1 ]
  [ "$(jq -r '.running[0].aliases[0]' "$A")" = r3 ]
  [ "$(jq -r '.running[0] | has("session_label") or has("session")' "$A")" = false ]
  [ "$(jq -r '[.next[].ref] | sort | join(",")' "$A")" = n1,n2,n3 ]
  [ "$(jq -r '.next[] | select(.text == "cut the release") | .aliases[0]' "$A")" = n3 ]
  [ "$(jq -r '.next[] | select(.text == "check tools/alpha-only.sh") | .aliases[0]' "$A")" = n5 ]
  [ "$(jq -r '.ref_counters | [.n, .k] | join(",")' "$A")" = 3,0 ]
  # the skipped row stays only in the old file
  ! jq -e '.. | strings | select(. == "retro across alpha and beta")' "$A" "$B" >/dev/null 2>&1
  jq -e '.next[] | select(.ref == "n2")' "$CLAUDE_CONFIG_DIR"/ccxp-ledger.json.migrated-* >/dev/null
  # the rendered ledger.md exists, and the real ledger.sh reads the slot (aliases survive a write)
  [ -f "$SD/alpha/ledger.md" ] && [ -f "$SD/beta/ledger.md" ]
  CCXP_LEDGER_FILE="$A" run bash "$L" show --all
  [ "$(jq -r '.running | length' <<<"$output")" = 1 ]
  CCXP_LEDGER_FILE="$A" bash "$L" next add "after migration" --context /tmp/x >/dev/null
  [ "$(jq -r '.next[] | select(.text == "cut the release") | .aliases[0]' "$A")" = n3 ]
  [ "$(jq -r '.next | length' "$A")" = 4 ]
}

@test "apply tolerates a missing or already existing empty slot folder and continues an existing slot's numbering" {
  mkdir -p "$SD/beta"
  echo '{"schema":4,"lifetime_jobs":4,"running":[{"job":4,"title":"live"}],"next":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":0,"s":0,"k":0}}' > "$SD/beta/ledger.json"
  mig --dry-run >/dev/null 2>&1; answer
  run mig --apply
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.running[].job] | sort | join(",")' "$SD/beta/ledger.json")" = 4,5,6,7 ]
  ls "$SD"/beta/ledger.json.bak-* >/dev/null
}

@test "apply is idempotent once the flag is on" {
  mig --dry-run >/dev/null 2>&1; answer
  mig --apply >/dev/null 2>&1
  before="$(cksum < "$SD/alpha/ledger.json")"
  run mig --apply
  [ "$status" -eq 0 ]; [[ "$output" == *"already isolated"* ]]
  [ "$(cksum < "$SD/alpha/ledger.json")" = "$before" ]
  run mig --dry-run
  [ "$status" -eq 0 ]; [[ "$output" == *"already isolated"* ]]
}

@test "rollback restores the old ledger and its markdown byte-identical, moves the flag and slot ledgers aside, and apply can run again" {
  mig --dry-run >/dev/null 2>&1; answer
  mig --apply >/dev/null 2>&1
  run mig --rollback
  [ "$status" -eq 0 ]
  [ "$(cksum < "$CCXP_LEDGER_FILE")" = "$ORIG_SUM" ]
  [ "$(cksum < "${CCXP_LEDGER_FILE%.json}.md")" = "$ORIG_MD_SUM" ]
  [ ! -e "$SD/.isolation" ]; ls "$SD"/.isolation.rolled-back-* >/dev/null
  [ ! -e "$SD/alpha/ledger.json" ]; ls "$SD"/alpha/ledger.json.rolled-back-* >/dev/null
  ! session_on=$(bash "$S" isolation status) 2>/dev/null
  # legacy behavior is back, and a second pass starts from the restored ledger (no rows placed twice)
  run bash "$L" show --brief
  [ "$status" -eq 0 ]
  mig --dry-run >/dev/null 2>&1; answer; sleep 1
  run mig --apply
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.next[].ref] | sort | join(",")' "$SD/alpha/ledger.json")" = n1,n2,n3 ]
}

@test "rollback refuses when a stray legacy ledger already sits at the old path" {
  mig --dry-run >/dev/null 2>&1; answer
  mig --apply >/dev/null 2>&1
  echo '{"schema":4}' > "$CCXP_LEDGER_FILE"
  run mig --rollback
  [ "$status" -eq 4 ]; [[ "$output" == *"stray"* ]]
  [ -f "$SD/.isolation" ]
}

@test "rollback with isolation off does nothing" {
  run mig --rollback
  [ "$status" -eq 0 ]; [ "$(cksum < "$CCXP_LEDGER_FILE")" = "$ORIG_SUM" ]
}

@test "a legacy ledger reappearing next to the flag (old plugin copy) makes ledger.sh warn; without the flag it is silent" {
  unset CCXP_LEDGER_FILE
  echo '{"schema":4,"running":[],"next":[],"parked":[],"threads":[]}' > "$CLAUDE_CONFIG_DIR/ccxp-ledger.json"
  run --separate-stderr bash "$L" render
  [[ "$stderr" != *"legacy ledger"* ]]
  mkdir -p "$SD"; : > "$SD/.isolation"
  run --separate-stderr bash "$L" render
  [[ "$stderr" == *"ccxp-ledger.json exists although per-session isolation is on"* ]]
  run --separate-stderr bash "$L" show --brief
  [[ "$stderr" != *"legacy ledger"* ]]
}

@test "flag absent and single session: ledger.sh output is byte-identical to before the new code touches anything" {
  run bash "$L" reply
  one="$output"
  mig --dry-run >/dev/null 2>&1
  run bash "$L" reply
  [ "$output" = "$one" ]
}

@test "usage errors" {
  run mig
  [ "$status" -eq 2 ]
  run mig --apply --rollback
  [ "$status" -eq 2 ]
  run mig --bogus
  [ "$status" -eq 2 ]
}

@test "an older-than-schema-4 or missing ledger is refused, nothing written" {
  echo '{"schema":3}' > "$CCXP_LEDGER_FILE"
  run mig --apply
  [ "$status" -eq 3 ]; [ ! -e "$SD/.isolation" ]
  run mig --dry-run
  [ "$status" -eq 3 ]
}

@test "a failure while writing slots puts every slot file back: no flag, no duplicate rows on retry" {
  mig --dry-run >/dev/null 2>&1; answer
  mkdir -p "$SD"; : > "$SD/beta"   # beta's folder cannot be created: alpha is written first, then the run fails
  run mig --apply
  [ "$status" -eq 1 ]
  [ ! -e "$SD/.isolation" ]; [ ! -e "$SD/alpha/ledger.json" ]
  [ "$(cksum < "$CCXP_LEDGER_FILE")" = "$ORIG_SUM" ]
  mv "$SD/beta" "$SD/beta.was-a-file"
  run mig --apply
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.next[].ref] | sort | join(",")' "$SD/alpha/ledger.json")" = n1,n2,n3 ]
}

@test "a row text with a newline stays one row" {
  jq '.next[1].text = "retro across\nalpha and beta"' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  [ "$status" -eq 0 ]
  [ "$(grep -c '^- \[' "$SD/migration-review.md")" = 4 ]
}

@test "rollback restores a slot ledger that held rows before the migration and warns about one that changed since" {
  mkdir -p "$SD/beta"
  pre='{"schema":4,"lifetime_jobs":4,"running":[{"job":4,"title":"live"}],"next":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":0,"s":0,"k":0}}'
  echo "$pre" > "$SD/beta/ledger.json"
  mig --dry-run >/dev/null 2>&1; answer
  mig --apply >/dev/null 2>&1
  CCXP_LEDGER_FILE="$SD/alpha/ledger.json" bash "$L" next add "added later" --context /tmp/x >/dev/null
  run --separate-stderr mig --rollback
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"alpha/ledger.json changed since the migration"* ]]
  [ "$(cat "$SD/beta/ledger.json")" = "$pre" ]
  jq -e '.next[] | select(.text == "added later")' "$SD"/alpha/ledger.json.rolled-back-* >/dev/null
}

@test "a corrupt slot ledger already in a folder stops the apply and is left untouched" {
  mig --dry-run >/dev/null 2>&1; answer
  mkdir -p "$SD/beta"; printf '{not json' > "$SD/beta/ledger.json"
  run mig --apply
  [ "$status" -eq 1 ]; [[ "$output" == *"not a ledger"* ]]
  [ "$(cat "$SD/beta/ledger.json")" = '{not json' ]
  [ ! -e "$SD/.isolation" ]; [ ! -e "$SD/alpha/ledger.json" ]
}

@test "a row opening with an owner/repo slug places to that repo when its registry record has no slug (T20261212-481207)" {
  mkdir -p "$WS/gamma"
  git -C "$WS/gamma" init -q
  git -C "$WS/gamma" remote add origin git@github.com:acme/gamma.git
  jq -n --arg a "$WS/alpha" --arg b "$WS/beta" --arg g "$WS/gamma" \
    '{repos: [{path: $a, name: "alpha", slug: "acme/alpha"}, {path: $b, name: "beta", slug: "acme/beta"}, {path: $g, name: "gamma"}]}' > "$CCXP_REPOS_FILE"
  jq '.next += [{"ref":"n7","text":"acme/gamma: tidy the docs","context":"","added_at":"2026-12-01T00:00:00Z"},
                {"ref":"n8","text":"src/gamma tidy","context":"","added_at":"2026-12-01T00:00:00Z"}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.new"
  mv "$CCXP_LEDGER_FILE.new" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  [ "$status" -eq 0 ]
  grep -Eq '^next +n7 +gamma ' <<<"$output"
  grep -Eq '^next +n8 +UNPLACED' <<<"$output"
  # the rows that placed before still place the same way
  grep -Eq '^next +n1 +alpha ' <<<"$output"
  grep -Eq '^running +r4 +beta ' <<<"$output"
}

# ---- anchors and hub membership (T20261212-344514; design T20261212-346166 sections 2 and 8) ----

anchor_fixture() {
  export CCXP_MIGRATE_ANCHORS="ccxp-skills reachy-mini pointer"
  mkdir -p "$WS/pointer/dev" "$WS/reachy-mini" "$WS/ccxp-skills" "$WS/synx-data-labs/sdl"
  printf '# Hub\n\n## Members\n\n- acme/alpha\n- acme/reachy-mini\n\n## Pins\n' > "$WS/pointer/dev/HUB.md"
  jq -n --arg a "$WS/alpha" --arg p "$WS/pointer" --arg r "$WS/reachy-mini" --arg c "$WS/ccxp-skills" --arg s "$WS/synx-data-labs/sdl" \
    '{repos: [{path: $a, name: "alpha", slug: "acme/alpha"}, {path: $p, name: "pointer", slug: "acme/pointer"},
              {path: $r, name: "reachy-mini", slug: "acme/reachy-mini"}, {path: $c, name: "ccxp-skills", slug: "acme/ccxp-skills"},
              {path: $s, name: "sdl", slug: "Synx-Data-Labs/sdl"}]}' > "$CCXP_REPOS_FILE"
  cat > "$CCXP_LEDGER_FILE" <<'J'
{"schema":5,"updated_at":"2026-12-12T00:00:00Z","lifetime_jobs":0,"running":[],
 "next":[
  {"ref":"n1","text":"member row","context":"","repo":"acme/alpha","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n2","text":"listed by the hub but its own anchor","context":"","repo":"acme/reachy-mini","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n3","text":"skills work","context":"","repo":"acme/ccxp-skills","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n4","text":"order a Mac charger","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n185","text":"calibrate the arm","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n5","text":"synx work","context":"","repo":"Synx-Data-Labs/sdl","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n6","text":"personal budget","context":"","added_at":"2026-12-01T00:00:00Z"},
  {"ref":"n7","text":"something with no evidence","context":"","added_at":"2026-12-01T00:00:00Z"}],
 "parked":[{"id":"k3","context":"","title":"old parked item"}],
 "done":[],"threads":[],"aliases":{},"ref_counters":{"n":185,"s":0,"k":3}}
J
}

@test "anchors: member repo routes to its hub, exact anchor name beats membership, repo-named anchor keeps its rows" {
  anchor_fixture
  run mig --dry-run
  [ "$status" -eq 0 ]
  grep -Eq '^next +n1 +pointer ' <<<"$output"
  grep -Eq '^next +n2 +reachy-mini ' <<<"$output"
  grep -Eq '^next +n3 +ccxp-skills ' <<<"$output"
  # a live/known anchor folder named like the repo also wins over membership
  mkdir -p "$SD/alpha"
  run mig --dry-run
  grep -Eq '^next +n1 +alpha ' <<<"$output"
}

@test "anchors: no answer is built in: every unplaced row is asked with an empty slot (T20261231-959746)" {
  anchor_fixture
  run mig --dry-run
  [ "$status" -eq 0 ]
  R="$SD/migration-review.md"
  for key in next:n4 next:n185 next:n6 next:n7 parked:k3; do
    grep -qF -- "- [$key] " "$R"
    grep -F -- "- [$key] " "$R" | grep -q 'slot: $'
  done
  # a repo is placed by what names it, whoever owns it
  grep -Eq '^next +n5 +sdl ' <<<"$output"
  run mig --apply
  [ "$status" -eq 3 ]
  [ ! -e "$SD/.isolation" ]
}

@test "anchors: no anchor is known until a slot, a session or CCXP_MIGRATE_ANCHORS names it (T20261231-959746)" {
  anchor_fixture
  unset CCXP_MIGRATE_ANCHORS
  run mig --dry-run
  [ "$status" -eq 0 ]
  # listed by the hub and not a known anchor: it goes to the hub
  grep -Eq '^next +n2 +pointer ' <<<"$output"
}

@test "anchors: apply places by anchor, skips skip rows, rollback restores the old ledger" {
  anchor_fixture
  mig --dry-run >/dev/null 2>&1
  for a in "next:n7 pointer" "next:n4 pointer" "next:n6 pointer" "next:n185 reachy-mini" "next:n5 skip" "parked:k3 skip"; do
    mig --answer "${a% *}" "${a#* }" >/dev/null 2>&1
  done
  run mig --apply
  [ "$status" -eq 0 ]
  [ "$(jq -c '[.next[].text] | sort' "$SD/pointer/ledger.json")" = '["member row","order a Mac charger","personal budget","something with no evidence"]' ]
  [ "$(jq -r '.next[].text' "$SD/reachy-mini/ledger.json" | sort)" = $'calibrate the arm\nlisted by the hub but its own anchor' ]
  [ "$(jq -r '.next[].text' "$SD/ccxp-skills/ledger.json")" = "skills work" ]
  [ ! -e "$SD/sdl" ]
  [ ! -e "$SD/alpha" ]
  [ "$(jq '.skipped' "$SD/.isolation")" = 2 ]
  # skipped rows stay only in the old file
  grep -q 'synx work' "$CCXP_LEDGER_FILE.migrated-"*
  run mig --rollback
  [ "$status" -eq 0 ]
  [ -f "$CCXP_LEDGER_FILE" ]
  [ ! -e "$SD/.isolation" ]
}

@test "anchors: a missing, unreadable or malformed HUB.md means no members, never an error" {
  anchor_fixture
  run bash -c 'rm "$1"' _ "$WS/pointer/dev/HUB.md"
  run mig --dry-run
  [ "$status" -eq 0 ]
  grep -Eq '^next +n1 +alpha ' <<<"$output"
  printf '\0garbage\n## Members\n- not a member line\n' > "$WS/pointer/dev/HUB.md"
  chmod 000 "$WS/pointer/dev/HUB.md"
  run mig --dry-run
  [ "$status" -eq 0 ]
  # root reads a 000 file; the unreadable case only proves anything for another user
  [ "$(id -u)" -eq 0 ] || grep -Eq '^next +n1 +alpha ' <<<"$output"
  chmod 600 "$WS/pointer/dev/HUB.md"
}

@test "anchors: with a current anchor (CCXP_SESSION) an unrouted repo goes to it" {
  anchor_fixture
  mkdir -p "$WS/gamma"; jq '.repos += [{path: "'"$WS/gamma"'", name: "gamma", slug: "acme/gamma"}]' "$CCXP_REPOS_FILE" > "$CCXP_REPOS_FILE.n" && mv "$CCXP_REPOS_FILE.n" "$CCXP_REPOS_FILE"
  jq '.next += [{"ref":"n9","text":"gamma chore","context":"","repo":"acme/gamma","added_at":"2026-12-01T00:00:00Z"}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  grep -Eq '^next +n9 +gamma ' <<<"$output"
  CCXP_SESSION=home-admin run mig --dry-run
  grep -Eq '^next +n9 +home-admin ' <<<"$output"
}

@test "anchors: text never moves a placed row" {
  anchor_fixture
  jq '.next += [{"ref":"n11","text":"see https://github.com/Synx-Data-Labs/x/pull/1","context":"","repo":"acme/ccxp-skills","added_at":"2026-12-01T00:00:00Z"}]' \
    "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  grep -Eq '^next +n11 +ccxp-skills ' <<<"$output"
}

@test "anchors: a hub repo's own rows stay in the hub even with a current anchor; an edited answer survives a re-run; CCXP_MIGRATE_ANCHORS overrides the known list" {
  anchor_fixture
  jq '.next += [{"ref":"n12","text":"hub chore","context":"","repo":"acme/pointer","added_at":"2026-12-01T00:00:00Z"}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  CCXP_SESSION=home-admin run mig --dry-run
  grep -Eq '^next +n12 +pointer ' <<<"$output"
  sed -i.orig -E 's/(\[next:n4\].*slot:).*/\1 ccxp-skills/' "$SD/migration-review.md"
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[next:n4\] .*slot: ccxp-skills$' "$SD/migration-review.md"
  CCXP_MIGRATE_ANCHORS="only-this" run mig --dry-run
  grep -Eq '^next +n3 +ccxp-skills ' <<<"$output"
  CCXP_MIGRATE_ANCHORS="only-this" CCXP_SESSION=home-admin run mig --dry-run
  grep -Eq '^next +n2 +pointer ' <<<"$output"
}

# ---- T20261213-426486: owner/repo text rows with no registry record; hub file read from origin (job #1103) ----

@test "a row opening with an owner/repo slug places to a known anchor even when no registry record names that repo (T20261213-426486)" {
  anchor_fixture
  # the registry has no ccxp-skills record at all (the owner's profile case): only the baked-in known anchor remains
  jq '.repos |= map(select(.name != "ccxp-skills"))' "$CCXP_REPOS_FILE" > "$CCXP_REPOS_FILE.n" && mv "$CCXP_REPOS_FILE.n" "$CCXP_REPOS_FILE"
  jq '.next += [{"ref":"n20","text":"xinzweb/ccxp-skills T20261125-288322 (migrate own blocks: to depends_on)","context":"","added_at":"2026-12-01T00:00:00Z"},
                {"ref":"n21","text":"xinzweb/unknown-repo do a thing","context":"","added_at":"2026-12-01T00:00:00Z"},
                {"ref":"n22","text":"ask xinzweb/ccxp-skills about it","context":"","added_at":"2026-12-01T00:00:00Z"},
                {"ref":"n23","text":"src/ccxp-skills-tool tidy","context":"","added_at":"2026-12-01T00:00:00Z"},
                {"ref":"n24","text":"xinzweb/ccxp-skills: release notes","context":"","repo":"xinzweb/ccxp-skills","added_at":"2026-12-01T00:00:00Z"}]
      | .done += [{"ref":"n175","text":"xinzweb/ccxp-skills T20261125-288322 shipped","context":"","closed_at":"2026-11-01T00:00:00Z"}]' \
    "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  [ "$status" -eq 0 ]
  grep -Eq '^next +n20 +ccxp-skills ' <<<"$output"
  grep -Eq '^done +n175 +ccxp-skills ' <<<"$output"
  grep -Eq '^next +n24 +ccxp-skills ' <<<"$output"
  # only a leading owner/name whose name is a known anchor places: others still need an answer
  grep -Eq '^next +n21 +UNPLACED' <<<"$output"
  grep -Eq '^next +n22 +UNPLACED' <<<"$output"
  grep -Eq '^next +n23 +UNPLACED' <<<"$output"
  # rows that placed before still place the same way
  grep -Eq '^next +n1 +pointer ' <<<"$output"
  grep -Eq '^next +n2 +reachy-mini ' <<<"$output"
}

@test "the leading owner/repo fallback follows CCXP_MIGRATE_ANCHORS (no known anchor, no placement)" {
  anchor_fixture
  jq '.repos |= map(select(.name != "ccxp-skills"))' "$CCXP_REPOS_FILE" > "$CCXP_REPOS_FILE.n" && mv "$CCXP_REPOS_FILE.n" "$CCXP_REPOS_FILE"
  jq '.next += [{"ref":"n20","text":"xinzweb/ccxp-skills T20261125-288322 (x)","context":"","added_at":"2026-12-01T00:00:00Z"}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  CCXP_MIGRATE_ANCHORS="only-this" run mig --dry-run
  grep -Eq '^next +n20 +UNPLACED' <<<"$output"
}

@test "hub members come from the clone's origin/main dev/HUB.md when the working tree lacks the file, read only (T20261213-426486)" {
  anchor_fixture
  # pointer is a git repo whose origin/main has dev/HUB.md; the working tree (a lagging shared clone) does not
  git -C "$WS/pointer" init -q -b main
  git -C "$WS/pointer" -c user.email=t@t -c user.name=t add dev/HUB.md
  git -C "$WS/pointer" -c user.email=t@t -c user.name=t commit -q -m hub
  git -C "$WS/pointer" update-ref refs/remotes/origin/main HEAD
  git -C "$WS/pointer" -c user.email=t@t -c user.name=t rm -q dev/HUB.md
  git -C "$WS/pointer" -c user.email=t@t -c user.name=t commit -q -m "working tree lags"
  [ ! -e "$WS/pointer/dev/HUB.md" ]
  HEAD_BEFORE="$(git -C "$WS/pointer" rev-parse HEAD)"
  run mig --dry-run
  [ "$status" -eq 0 ]
  grep -Eq '^next +n1 +pointer ' <<<"$output"
  grep -Eq '^next +n2 +reachy-mini ' <<<"$output"
  # nothing in the clone changed
  [ "$(git -C "$WS/pointer" rev-parse HEAD)" = "$HEAD_BEFORE" ]
  [ ! -e "$WS/pointer/dev/HUB.md" ]
  [ -z "$(git -C "$WS/pointer" status --porcelain)" ]
}

# ---- T20261213-256493: a recorded answer is kept verbatim (job #2) ----

# slot_has <slot> <jq filter over the slot ledger>
slot_has() { jq -e "$2" "$SD/$1/ledger.json" >/dev/null; }

@test "answers: recorded for placed rows of every kind (thread, next, parked, done); they survive dry-run and questions, and win at apply" {
  mig --dry-run >/dev/null 2>&1
  run mig --answer thread:beta-thread alpha; [ "$status" -eq 0 ]
  run mig --answer next:n1 beta; [ "$status" -eq 0 ]
  run mig --answer parked:k2 alpha; [ "$status" -eq 0 ]
  run mig --answer done:0:n0 alpha; [ "$status" -eq 0 ]
  for i in 1 2; do
    mig --dry-run >/dev/null 2>&1
    mig --answer next:n3 alpha >/dev/null 2>&1
    bash "$REPO_ROOT/migrate/migrations/7.8.0-session-isolation.sh" questions >/dev/null 2>&1
    grep -q '^- \[thread:beta-thread\] .*slot: alpha$' "$SD/migration-review.md"
    grep -q '^- \[next:n1\] .*slot: beta$' "$SD/migration-review.md"
    grep -q '^- \[parked:k2\] .*slot: alpha$' "$SD/migration-review.md"
    grep -q '^- \[done:0:n0\] .*slot: alpha$' "$SD/migration-review.md"
  done
  [ "$(cat "$SD/migration-answers.tsv" | wc -l | tr -d ' ')" = 5 ]
  # an old review file without the store still keeps its answers (the store is rebuilt from it)
  mv "$SD/migration-answers.tsv" "$BATS_TEST_TMPDIR/store.bak"
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[next:n1\] .*slot: beta$' "$SD/migration-review.md"
  answer
  run mig --apply
  [ "$status" -eq 0 ]
  slot_has alpha '[.threads[].slug] | index("beta-thread") != null'
  slot_has alpha '[.parked[].title] | index("beta parked T20261202-000002") != null'
  slot_has alpha '[.done[].text] | index("old thing") != null'
  slot_has beta '[.next[].text] | index("do T20261201-000001 soon") != null'
  ! slot_has alpha '[.next[].text] | index("do T20261201-000001 soon") != null'
}

@test "answers: an answer survives the row's classification changing afterwards (conflict row becomes placed, then unplaced)" {
  jq '.threads += [{"slug":"t-conflict","title":"alpha and beta","state":"open","question":"","question_ref":"","question_at":"","links":{"tasks":[],"prs":[],"jobs":[],"decisions":[]},"briefing":"","created_at":"","updated_at":""}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  grep -Eq '^thread +t-conflict +UNPLACED' <<<"$output"
  run mig --answer thread:t-conflict pointer; [ "$status" -eq 0 ]
  # the thread's text now names beta only: the classifier places it to beta
  jq '(.threads[] | select(.slug == "t-conflict") | .title) = "beta only"' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run mig --dry-run
  grep -Eq '^thread +t-conflict +beta ' <<<"$output"
  grep -q '^- \[thread:t-conflict\] .*slot: pointer$' "$SD/migration-review.md"
  # and later it conflicts again
  jq '(.threads[] | select(.slug == "t-conflict") | .title) = "alpha and beta again"' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[thread:t-conflict\] .*slot: pointer$' "$SD/migration-review.md"
  run bash "$REPO_ROOT/migrate/migrations/7.8.0-session-isolation.sh" questions
  ! grep -q 't-conflict' <<<"$output"
  # a row that left the ledger keeps its answer, listed as no longer there, never lost
  jq '.threads |= map(select(.slug != "t-conflict"))' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[thread:t-conflict\] (no longer in the ledger) | slot: pointer$' "$SD/migration-review.md"
  grep -q "^thread:t-conflict"$'\t'"pointer$" "$SD/migration-answers.tsv"
}

@test "answers: a hub anchor answer is placed verbatim, never swapped for a member repo's slot" {
  anchor_fixture
  jq '.threads = [{"slug":"t-hub","title":"alpha and reachy-mini","state":"open","question":"","question_ref":"","question_at":"","links":{"tasks":[],"prs":[],"jobs":[],"decisions":[]},"briefing":"","created_at":"","updated_at":""},
                  {"slug":"t-member","title":"x","repo":"acme/alpha","state":"open","question":"","question_ref":"","question_at":"","links":{"tasks":[],"prs":[],"jobs":[],"decisions":[]},"briefing":"","created_at":"","updated_at":""}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  mkdir -p "$SD/alpha"   # a member's own slot folder exists, as lawyer/trade do for pointer
  run mig --dry-run
  grep -Eq '^thread +t-hub +UNPLACED' <<<"$output"
  grep -Eq '^thread +t-member +alpha ' <<<"$output"
  run mig --answer thread:t-hub pointer; [ "$status" -eq 0 ]
  run mig --answer thread:t-member pointer; [ "$status" -eq 0 ]
  mig --dry-run >/dev/null 2>&1
  grep -q '^- \[thread:t-hub\] .*slot: pointer$' "$SD/migration-review.md"
  grep -q '^- \[thread:t-member\] .*slot: pointer$' "$SD/migration-review.md"
  sed -i.orig -E -e 's/(slot:)[[:space:]]*$/\1 skip/' "$SD/migration-review.md"
  run mig --apply
  [ "$status" -eq 0 ]
  slot_has pointer '[.threads[].slug] | contains(["t-hub", "t-member"])'
  [ ! -s "$SD/alpha/ledger.json" ] || ! slot_has alpha '.threads | length > 0'
}

@test "answers: concurrent answers lose none of each other" {
  mig --dry-run >/dev/null 2>&1
  local pids=() k
  for k in running:5 next:n2 next:n3 next:n6 parked:k2 next:n1 done:0:n0 thread:beta-thread; do
    mig --answer "$k" alpha >/dev/null 2>&1 &
    pids+=($!)
  done
  for k in "${pids[@]}"; do wait "$k"; done
  [ "$(grep -c 'slot: alpha$' "$SD/migration-review.md")" = 8 ]
  [ "$(wc -l < "$SD/migration-answers.tsv" | tr -d ' ')" = 8 ]
  [ ! -e "$SD/.migration-review.lock" ]
}

@test "answers: bad input is refused and records nothing" {
  mig --dry-run >/dev/null 2>&1
  run mig --answer next:n999 alpha; [ "$status" -eq 2 ]
  run mig --answer next:n1 "not a label!"; [ "$status" -eq 2 ]
  run mig --answer next:n1; [ "$status" -eq 2 ]
  [ ! -e "$SD/migration-answers.tsv" ]
}

# three queued jobs in the old ledger, with their saved prompts and one bound checks file
queued_rows() {
  mkdir -p "$CLAUDE_CONFIG_DIR/ccxp-prompts" "$CCXP_LEDGER_FILE.checks"
  local n
  for n in 10 11 12; do echo "prompt of $n" > "$CLAUDE_CONFIG_DIR/ccxp-prompts/$n.md"; done
  echo '{"sha":"s"}' > "$CCXP_LEDGER_FILE.checks/11.json"
  jq '.lifetime_jobs = 12 | .queued = [
    ({job: 10, repo: "acme/alpha", flags: "repo-changing"}, {job: 11, repo: "acme/beta", flags: ""}, {job: 12, repo: "acme/alpha", flags: "a,b"})
    | . + {title: ("queued \(.job)"), context: "", prompt: "${CLAUDE_CONFIG_DIR}/ccxp-prompts/\(.job).md", agent: "general-purpose/sonnet",
           task: "", no_task: "n", queued_at: "09:00", queued_on: "2026-12-01"}]' "$CCXP_LEDGER_FILE" > "$CCXP_LEDGER_FILE.n"
  mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
}

# "<title> <flags> <prompt text>" per queued row of a slot, in order; the prompt must be the slot's own copy
queued_of() {
  local t f p
  while IFS=$'\t' read -r t f p; do
    p="${p/\$\{CLAUDE_CONFIG_DIR\}/$CLAUDE_CONFIG_DIR}"
    [[ "$p" == "$SD/$1/prompts/"* ]] || { echo "not the slot's copy: $p"; return 1; }
    echo "$t|$f|$(cat "$p")"
  done < <(jq -r '(.queued // [])[] | [.title, (.flags | if . == "" then "-" else . end), .prompt] | @tsv' "$SD/$1/ledger.json")
}

@test "apply: queued jobs go to their slots with their saved prompts, order, flags and checks" {
  queued_rows
  run mig --dry-run
  grep -Eq '^queued +q10 +alpha ' <<<"$output"
  grep -Eq '^queued +q11 +beta ' <<<"$output"
  answer
  run mig --apply
  [ "$status" -eq 0 ]
  [ "$(queued_of alpha)" = "queued 10|repo-changing|prompt of 10"$'\n'"queued 12|a,b|prompt of 12" ]
  [ "$(queued_of beta)" = "queued 11|-|prompt of 11" ]
  b="$(jq '.queued[0].job' "$SD/beta/ledger.json")"
  [ -f "$SD/beta/ledger.json.checks/$b.json" ]
  [ "$(jq '.lifetime_jobs >= ([.queued[].job, .running[].job] | max)' "$SD/beta/ledger.json")" = true ]
}

@test "apply: refused, and nothing written, when a queued job's saved prompt is gone" {
  queued_rows
  mv "$CLAUDE_CONFIG_DIR/ccxp-prompts/11.md" "$BATS_TEST_TMPDIR/11.md"
  run mig --dry-run
  answer
  run mig --apply
  [ "$status" -eq 3 ]
  grep -q "queued r11" <<<"$output"
  [ ! -e "$SD/.isolation" ]
  [ ! -e "$SD/alpha/ledger.json" ] && [ ! -e "$SD/beta/ledger.json" ]
  [ -f "$CCXP_LEDGER_FILE" ]
}

@test "apply refuses a review list that an earlier version filled in, until it is written again (T20261231-959746)" {
  mig --dry-run >/dev/null 2>&1; answer
  local review
  review="$SD/migration-review.md"   # not its .orig, which answer() leaves beside it
  printf 'A slot already filled in is a default from the owner answers or your own answer.\n' >> "$review"
  run mig --apply
  [ "$status" -eq 3 ]
  [[ "$output" == *"earlier version"* ]]
  mig --dry-run >/dev/null 2>&1
  grep -q 'slot: lines were not taken over' "$review"
  grep -q 'default from the owner answers' "$review.earlier"
  run mig --apply
  [ "$status" -eq 3 ]
  [[ "$output" == *"have no answer"* ]]
  answer
  run mig --apply
  [ "$status" -eq 0 ]
}

@test "a ledger row's words do not make a new review list an old one (T20261231-959746)" {
  mig --dry-run >/dev/null 2>&1; answer
  local review
  review="$SD/migration-review.md"   # not its .orig, which answer() leaves beside it
  printf 'A row reading: default from the owner answers\n' >> "$review"
  run mig --apply
  [ "$status" -eq 0 ]
}
