#!/usr/bin/env bats
# A test run must not write into the caller's profile (T20261214-387988): the
# sandbox in test_helper.bash, loaded by every bats file.

load test_helper

# An agent session's profile: isolation on, with a decision and an authorization
# that the ledger tests would retire, supersede or overwrite if they reached it.
make_decoy() {
  mkdir -p "$1/ccxp-sessions"
  : > "$1/ccxp-sessions/.isolation"
  printf '%s\n' '{"schema":1,"counter":2,"decisions":[{"ref":"d1","text":"owner rule","status":"active"},{"ref":"d2","text":"owner rule 2","status":"active"}]}' \
    > "$1/ccxp-decisions.json"
  printf '%s\n' '{"tagging":{"value":"no","note":"","quote":"","date":""}}' > "$1/ccxp-authz.json"
}

# Every directory and every file, with its checksum, of the two decoy profiles.
# The rest of the decoy HOME is not a profile: npm keeps its cache there.
snapshot() {
  (cd "$1" && { find profile home/.claude -type d; find profile home/.claude -type f -exec cksum {} +; } | LC_ALL=C sort)
}

@test "every bats file loads test_helper" {
  cd "$REPO_ROOT"
  local f missing=""
  while IFS= read -r f; do
    grep -qE '^load (\.\./tests/)?test_helper$' "$f" || missing+="$f "
  done < <(git ls-files '*.bats')
  echo "missing: $missing"
  [ -z "$missing" ]
}

@test "the sandbox overrides what the caller exported" {
  run env HOME=/caller CLAUDE_CONFIG_DIR=/caller CCXP_PROFILE_DIR=/caller CCXP_DECISIONS_FILE=/caller/d.json \
    CCXP_AUTHZ_FILE=/caller/a.json CCXP_SESSIONS_DIR=/caller/s CCXP_LEDGER_FILE=/caller/l.json \
    CCXP_LOCK_WAIT_SCALE=6 BATS_TEST_DIRNAME="$REPO_ROOT/tests" BATS_RUN_TMPDIR="$BATS_TEST_TMPDIR" \
    bash -c '. "$BATS_TEST_DIRNAME/test_helper.bash"
      echo "$CLAUDE_CONFIG_DIR $HOME"
      echo "${CCXP_PROFILE_DIR-}${CCXP_DECISIONS_FILE-}${CCXP_AUTHZ_FILE-}${CCXP_SESSIONS_DIR-}${CCXP_LEDGER_FILE-}"
      echo "$CCXP_LOCK_WAIT_SCALE"'
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "$BATS_TEST_TMPDIR/"*"/.claude $BATS_TEST_TMPDIR/"* ]]
  [ "${lines[1]}" = "6" ]
}

@test "a run under an isolated profile leaves it unchanged" {
  local decoy="$BATS_TEST_TMPDIR/decoy" before after p
  # Both ways a test can reach a profile: CLAUDE_CONFIG_DIR, and $HOME/.claude.
  p="$decoy/profile"
  make_decoy "$p"
  make_decoy "$decoy/home/.claude"
  before="$(snapshot "$decoy")"
  cd "$REPO_ROOT"
  # The tests that write decisions or authorizations, the entries agents read as
  # owner rules. The sandbox works per file, so this subset stands for the rest.
  run env HOME="$decoy/home" CLAUDE_CONFIG_DIR="$p" CCXP_PROFILE_DIR="$p" CCXP_SESSIONS_DIR="$p/ccxp-sessions" \
    CCXP_DECISIONS_FILE="$p/ccxp-decisions.json" CCXP_AUTHZ_FILE="$p/ccxp-authz.json" \
    CCXP_LEDGER_FILE="$p/ccxp-ledger.json" \
    bash .github/scripts/run-bats.sh --filter '([Dd]ecision|authz|[Aa]uthoriz)' \
    tests/ledger.bats tests/agent_pairing.bats tests/ledger_threads.bats 3>&-
  echo "$output" | grep -v '^ok ' || true
  [ "$status" -eq 0 ]
  # An empty selection would prove nothing.
  [ "$(grep -c '^ok ' <<<"$output")" -ge 50 ]
  after="$(snapshot "$decoy")"
  diff <(printf '%s\n' "$before") <(printf '%s\n' "$after")
}
