#!/usr/bin/env bats
# check/scripts/throwaway-profile.sh: a self-check's test run stays out of the real profile (T20261231-959746).

load test_helper
RUN="$REPO_ROOT/check/scripts/throwaway-profile.sh"

@test "inherited profile, ledger and token variables are gone; writes land in the folder" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/real" CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/real/l.json" SLACK_BOT_TOKEN=x
  export CLAIMANT_STATE_DIR="$BATS_TEST_TMPDIR/real" ENV_FILE="$BATS_TEST_TMPDIR/real/env"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  run bash "$RUN" "$BATS_TEST_TMPDIR/t" bash -c 'echo hi > "$CLAUDE_CONFIG_DIR/seen"; echo "${CCXP_LEDGER_FILE:-none} ${SLACK_BOT_TOKEN:-none} ${CLAIMANT_STATE_DIR:-none} ${ENV_FILE:-none} $HOME"'
  [ "$status" -eq 0 ]
  [[ "$output" == "none none none none "*"/t/home" ]]
  [ -f "$BATS_TEST_TMPDIR/t/profile/seen" ]
  [ ! -e "$BATS_TEST_TMPDIR/real/seen" ]
}

@test "usage, and the self-check's rules name the script" {
  run bash "$RUN" only-a-folder
  [ "$status" -eq 64 ]
  grep -q 'check/scripts/throwaway-profile.sh <your folder> <command>' "$REPO_ROOT/check/verbs/skills.md"
}
