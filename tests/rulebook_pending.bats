#!/usr/bin/env bats
# Pending-export marker + hook (T20261211-419206). Temp files only; the real profile dir is never read or written.

load test_helper

setup() {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-sessions"   # never read the real session registry
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/profile/ccxp-ledger.json"
  export CCXP_DECISIONS_FILE="$BATS_TEST_TMPDIR/profile/ccxp-decisions.json"
  unset CCXP_RULEBOOK_FILE
  LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
  PEND="$REPO_ROOT/agent-pairing/scripts/rulebook-pending.sh"
  HOOK="$REPO_ROOT/hooks/rulebook-hook.sh"
  MARK="$CCXP_DECISIONS_FILE"; MARK="${MARK%.json}.rulebook-pending"
  cd "$BATS_TEST_TMPDIR"
}

hook() { jq -cn --arg e "${1:-UserPromptSubmit}" '{hook_event_name: $e, prompt: "hi"}' | "$HOOK"; }

@test "key unset: decision writes create no marker and the hook is silent" {
  run bash "$LEDGER" decision add "[T1] never push to main"
  [ "$status" -eq 0 ]
  [ ! -e "$MARK" ]
  run hook
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$PEND" status
  [ "$status" -eq 1 ]
}

@test "key set: add, supersede and retire each set the marker" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  run bash "$LEDGER" decision add "first rule"
  [ "$status" -eq 0 ]; [ -f "$MARK" ]
  rm -f "$MARK"
  run bash "$LEDGER" decision supersede d1 "second rule"
  [ "$status" -eq 0 ]; [ -f "$MARK" ]
  rm -f "$MARK"
  run bash "$LEDGER" decision retire d2 "obsolete"
  [ "$status" -eq 0 ]; [ -f "$MARK" ]
  run bash "$PEND" status
  [ "$status" -eq 0 ]; [ "$output" = pending ]
}

@test "hook surfaces once per marker, at session start and on a reply" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  bash "$LEDGER" decision add "a rule" >/dev/null
  run hook SessionStart
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.hookEventName <<<"$output")" = SessionStart ]
  jq -r .hookSpecificOutput.additionalContext <<<"$output" | grep -q "export pending"
  run hook UserPromptSubmit
  [ "$status" -eq 0 ]; [ -z "$output" ]
  sleep 1
  bash "$LEDGER" decision add "another rule" >/dev/null
  run hook UserPromptSubmit
  [ -n "$output" ]
  [ "$(jq -r .hookSpecificOutput.hookEventName <<<"$output")" = UserPromptSubmit ]
}

@test "export renders the rule book and clears the marker" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  bash "$LEDGER" decision add "[T1] keep it small" >/dev/null
  [ -f "$MARK" ]
  run bash "$PEND" export
  [ "$status" -eq 0 ]
  [ ! -e "$MARK" ]; [ ! -e "$MARK.surfaced" ]
  grep -q "keep it small" "$CCXP_RULEBOOK_FILE"
  run hook
  [ -z "$output" ]
}

@test "failed export keeps the marker" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  bash "$LEDGER" decision add "x" >/dev/null
  echo '{not json' > "$CCXP_DECISIONS_FILE"
  run bash "$PEND" export
  [ "$status" -ne 0 ]
  [ -f "$MARK" ]
}

@test "hook is silent and exits 0 on garbage input and on an unwritable marker dir" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  run bash -c 'echo "not json" | "$0"' "$HOOK"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  CCXP_DECISIONS_FILE=/nonexistent/dir/d.json run bash "$PEND" mark
  [ "$status" -eq 0 ]
}

@test "enforce marks too, and the default path follows CCXP_LEDGER_FILE when no decisions file is set" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  bash "$LEDGER" decision add "a rule" >/dev/null
  rm -f "$MARK"
  run bash "$LEDGER" decision enforce d1 tests/x.bats
  [ "$status" -eq 0 ]; [ -f "$MARK" ]
  unset CCXP_DECISIONS_FILE CCXP_PROFILE_DIR
  run bash "$PEND" status
  [ "$status" -eq 0 ]
}

@test "a decision written during export keeps the marker" {
  export CCXP_RULEBOOK_FILE="$BATS_TEST_TMPDIR/rb/rules.md"
  bash "$LEDGER" decision add "a rule" >/dev/null
  fake="$BATS_TEST_TMPDIR/fake"; mkdir -p "$fake"
  cp "$PEND" "$fake/rulebook-pending.sh"; cp "$REPO_ROOT/agent-pairing/scripts/rulebook-path.sh" "$fake/"
  mkdir -p "$BATS_TEST_TMPDIR/_session"; cp "$REPO_ROOT/_session/profile-dir.sh" "$BATS_TEST_TMPDIR/_session/" 2>/dev/null || true
  printf '#!/usr/bin/env bash\nsleep 1\nprintf "# x\\n"\n' > "$fake/render-rulebook.sh"
  sleep 1
  ( bash "$fake/rulebook-pending.sh" export ) &
  sleep 0.3
  rm -f "$MARK"; bash "$PEND" mark   # simulates a newer write after the render started
  wait
  [ -f "$MARK" ]
}
