#!/usr/bin/env bats
# migrate/scripts/migrate.sh and migrate/migrations/7.8.0-session-isolation.sh (T20261212-373549). Scratch dirs only: every
# path lives under $BATS_TEST_TMPDIR; nothing reads or writes a real profile or the owner's shims.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_SESSIONS_DIR="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  export CCXP_LEDGER_FILE="$CLAUDE_CONFIG_DIR/ccxp-ledger.json" CCXP_REPOS_FILE="$CLAUDE_CONFIG_DIR/ccxp-repos.json"
  unset CCXP_SESSION CCXP_DECISIONS_FILE CCXP_MIGRATIONS_DIR
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR/ccxp-context"
  # the ccxp-gh install unit (7.17.0) is due on a fixture machine; this file is about the isolation unit, so the owner "declined" it
  echo skip > "$CLAUDE_CONFIG_DIR/ccxp-gh-install.answer"
  M="$REPO_ROOT/migrate/scripts/migrate.sh"; SD="$CCXP_SESSIONS_DIR"; WS="$BATS_TEST_TMPDIR/ws"
  ID=7.8.0-session-isolation
  mkdir -p "$WS/alpha/dev/TODO" "$WS/beta/dev/TODO"
  : > "$WS/alpha/dev/TODO/T20261201-000001-alpha-task.md"
  jq -n --arg a "$WS/alpha" --arg b "$WS/beta" \
    '{repos: [{path: $a, name: "alpha", slug: "acme/alpha"}, {path: $b, name: "beta", slug: "acme/beta"}]}' > "$CCXP_REPOS_FILE"
  cat > "$CCXP_LEDGER_FILE" <<'J'
{"schema":5,"updated_at":"2026-12-12T00:00:00Z","lifetime_jobs":9,
 "running":[
  {"job":3,"title":"alpha job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:00","repo":"acme/alpha"},
  {"job":5,"title":"mystery job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:10"}],
 "next":[{"ref":"n1","text":"do T20261201-000001 soon","context":"","added_at":"2026-12-01T00:00:00Z"}],
 "done":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{"n":1,"s":0,"k":0}}
J
  chmod 600 "$CCXP_LEDGER_FILE"
  echo '# CCXP ledger (rendered)' > "${CCXP_LEDGER_FILE%.json}.md"
}

# a fake unit dir for the contract tests
fake_unit() {
  export CCXP_MIGRATIONS_DIR="$BATS_TEST_TMPDIR/units"; mkdir -p "$CCXP_MIGRATIONS_DIR"
  cat > "$CCXP_MIGRATIONS_DIR/1.0.0-fake.sh" <<'U'
#!/usr/bin/env bash
case "${1:-}" in
  title) echo "fake data" ;;
  detect) [ -f "$CCXP_PROFILE_DIR/legacy" ] ;;
  apply) rm -f "$CCXP_PROFILE_DIR/legacy" ;;
  verify) [ ! -f "$CCXP_PROFILE_DIR/legacy" ] ;;
  *) exit 0 ;;
esac
U
  cat > "$CCXP_MIGRATIONS_DIR/1.1.0-other.sh" <<'U'
#!/usr/bin/env bash
case "${1:-}" in title) echo "other data" ;; detect) exit 1 ;; *) exit 0 ;; esac
U
}

@test "contract: detect lists only due units, list shows all, a unit that errors is not due" {
  fake_unit
  run bash "$M" detect; [ "$status" -eq 0 ]; [ -z "$output" ]
  touch "$CCXP_PROFILE_DIR/legacy"
  run bash "$M" detect; [ "$output" = $'1.0.0-fake\tfake data' ]
  run bash "$M" list; [[ "$output" == *$'1.0.0-fake\tdue\tfake data'* && "$output" == *$'1.1.0-other\tok\tother data'* ]]
  printf '#!/usr/bin/env bash\nexit 7\n' > "$CCXP_MIGRATIONS_DIR/1.2.0-broken.sh"
  run bash "$M" detect; [ "$output" = $'1.0.0-fake\tfake data' ]
}

@test "contract: apply and verify run through the dispatcher and are logged (mode 600, no data)" {
  fake_unit; touch "$CCXP_PROFILE_DIR/legacy"
  run bash "$M" apply 1.0.0-fake; [ "$status" -eq 0 ]
  run bash "$M" verify 1.0.0-fake; [ "$status" -eq 0 ]
  run bash "$M" detect; [ -z "$output" ]
  LOG="$CCXP_PROFILE_DIR/ccxp-migrate.log"
  [ "$(stat -c %a "$LOG" 2>/dev/null || stat -f %Lp "$LOG")" = 600 ]
  grep -Eq '^[0-9TZ:-]+'$'\t''1.0.0-fake'$'\t''apply'$'\t''0$' "$LOG"
  grep -Eq $'\t''verify'$'\t''0$' "$LOG"
  run bash "$M" status; [[ "$output" == *"1.0.0-fake"*"last:"*"verify exit 0"* ]]
}

@test "dispatcher: unknown id and bad usage fail with exit 2, path traversal is refused" {
  fake_unit
  run bash "$M" apply nope; [ "$status" -eq 2 ]
  run bash "$M" apply ../x; [ "$status" -eq 2 ]
  run bash "$M" frobnicate; [ "$status" -eq 2 ]
  run bash "$M" apply; [ "$status" -eq 2 ]
}

@test "nudge: one line naming what is due, never applies, silent when nothing is due" {
  fake_unit
  run bash "$M" nudge; [ "$status" -eq 0 ]; [ -z "$output" ]
  touch "$CCXP_PROFILE_DIR/legacy"
  run bash "$M" nudge; [ "$status" -eq 0 ]
  [ "$(jq -r .systemMessage <<<"$output")" = "1 upgrade step due (fake data): run /migrate" ]
  [ "$(jq -r .hookSpecificOutput.hookEventName <<<"$output")" = SessionStart ]
  [ -f "$CCXP_PROFILE_DIR/legacy" ]
  [ ! -f "$CCXP_PROFILE_DIR/ccxp-migrate.log" ]
}

@test "nudge: plural counts the due steps and lists every title; a unit that is ok is not counted" {
  fake_unit; touch "$CCXP_PROFILE_DIR/legacy"
  cat > "$CCXP_MIGRATIONS_DIR/1.2.0-second.sh" <<'U'
#!/usr/bin/env bash
case "${1:-}" in title) echo "second step" ;; detect) exit 0 ;; *) exit 0 ;; esac
U
  run bash "$M" nudge; [ "$status" -eq 0 ]
  [ "$(jq -r .systemMessage <<<"$output")" = "2 upgrade steps due (fake data, second step): run /migrate" ]
  [ "$(jq -r .hookSpecificOutput.additionalContext <<<"$output")" = "2 upgrade steps due (fake data, second step): run /migrate" ]
  [ -f "$CCXP_PROFILE_DIR/legacy" ]
  [ ! -f "$CCXP_PROFILE_DIR/ccxp-migrate.log" ]
}

@test "status: rows first, then the four-line owner checklist after an update" {
  fake_unit
  run bash "$M" status; [ "$status" -eq 0 ]
  [[ "$output" == *$'1.0.0-fake\tok\tfake data\tlast: never run'* ]]
  [[ "$output" == *"After a plugin update:"* ]]
  [[ "$output" == *"1. Update the plugin (/plugin)."* ]]
  [[ "$output" == *"2. Reload or restart the session."* ]]
  [[ "$output" == *"3. Run /migrate until every unit above shows ok (data and install steps alike)."* ]]
  [[ "$output" == *"4. Read the release notes: Deprecated, Removed, Migrations due, Owner steps after updating."* ]]
  [ "$(grep -c '^[1-4]\. ' <<<"$output")" -eq 4 ]
  # rows come before the checklist
  [ "$(grep -n 'fake data' <<<"$output" | head -1 | cut -d: -f1)" -lt "$(grep -n 'After a plugin update' <<<"$output" | cut -d: -f1)" ]
}

@test "status: the checklist is also printed when no unit exists, and list stays rows only" {
  export CCXP_MIGRATIONS_DIR="$BATS_TEST_TMPDIR/none"
  run bash "$M" status; [ "$status" -eq 0 ]; [[ "$output" == *"4. Read the release notes"* ]]
  fake_unit
  run bash "$M" list; [ "$status" -eq 0 ]; [[ "$output" != *"After a plugin update"* ]]
}

@test "nudge is silent with a missing units dir" {
  export CCXP_MIGRATIONS_DIR="$BATS_TEST_TMPDIR/none"
  run bash "$M" nudge; [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "hooks.json registers the nudge on SessionStart" {
  jq -e '[.hooks.SessionStart[] | select(.matcher == "startup") | .hooks[].command | select(contains("migrate/scripts/migrate.sh") and contains("nudge"))] | length == 1' "$REPO_ROOT/hooks/hooks.json" >/dev/null
}

@test "isolation: detect is due only with legacy rows and no flag; nudge names session isolation" {
  run bash "$M" detect; [ "$output" = $'7.8.0-session-isolation\tsession isolation' ]
  run bash "$M" nudge; [ "$(jq -r .systemMessage <<<"$output")" = "1 upgrade step due (session isolation): run /migrate" ]
  mkdir -p "$SD"; touch "$SD/.isolation"
  run bash "$M" detect; [ -z "$output" ]
  rm "$SD/.isolation"; echo '{"running":[],"next":[],"parked":[]}' > "$CCXP_LEDGER_FILE"
  run bash "$M" detect; [ -z "$output" ]
  rm "$CCXP_LEDGER_FILE"
  run bash "$M" detect; [ -z "$output" ]
}

@test "isolation: dry run, questions, answers, apply, verify, then not due; rollback makes it due again" {
  run bash "$M" dry-run $ID; [ "$status" -eq 0 ]
  [ ! -e "$SD/.isolation" ]
  run bash "$M" questions $ID; [ "$status" -eq 0 ]
  [[ "$output" == "running:5"$'\t'* ]]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 1 ]
  run bash "$M" apply $ID; [ "$status" -eq 3 ]
  [ ! -e "$SD/.isolation" ]
  run bash "$M" answer $ID running:5 "not a label!"; [ "$status" -eq 2 ]
  run bash "$M" answer $ID running:99 beta; [ "$status" -eq 2 ]
  run bash "$M" answer $ID running:5 beta; [ "$status" -eq 0 ]
  grep -q '^- \[running:5\] .*slot: beta$' "$SD/migration-review.md"
  run bash "$M" questions $ID; [ -z "$output" ]
  run bash "$M" apply $ID; [ "$status" -eq 0 ]
  run bash "$M" verify $ID; [ "$status" -eq 0 ]
  run bash "$M" detect; [ -z "$output" ]
  grep -q "answer"$'\t'"0$" "$CCXP_PROFILE_DIR/ccxp-migrate.log"
  ! grep -q "beta" "$CCXP_PROFILE_DIR/ccxp-migrate.log"
  run bash "$M" rollback $ID; [ "$status" -eq 0 ]
  [ -f "$CCXP_LEDGER_FILE" ]
  run bash "$M" detect; [ "$output" = $'7.8.0-session-isolation\tsession isolation' ]
}

@test "skill: /migrate and /task migrate descriptions are distinct; hud-ledger.md line 7 no longer names ccxp-ledger.md" {
  grep -q '^name: migrate$' "$REPO_ROOT/migrate/SKILL.md"
  grep -qi 'plugin update' "$REPO_ROOT/migrate/SKILL.md"
  grep -q '^description:.*task file' "$REPO_ROOT/task/SKILL.md"
  ! sed -n 7p "$REPO_ROOT/agent-pairing/hud-ledger.md" | grep -q 'ccxp-ledger.md'
}
