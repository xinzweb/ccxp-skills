#!/usr/bin/env bats
# Per-session isolation, sub-task 6 persona (T20261212-295745): text/structure checks only, no ledger or profile touched.

load test_helper
setup() { P="$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"; }

@test "persona: the start and finish lines carry CCXP_LEDGER_FILE=<abs path>" {
  # dispatch.sh writes both lines into the brief (tests/dispatch.bats reads a filled one)
  grep -qF 'start` line (this session'"'"'s `CCXP_LEDGER_FILE`' "$P"
  local d="$REPO_ROOT/agent-pairing/scripts/dispatch.sh"
  grep -qF 'start_line="CCXP_LEDGER_FILE=$ledger_q bash' "$d"
  grep -qF 'finish_line="CCXP_LEDGER_FILE=$ledger_q bash' "$d"
}

@test "persona: no Ledger: footer rule; replies use reply --no-footer and any path comes from file --md, not a hardcoded profile path" {
  ! grep -q 'End every reply with the footer line' "$P"
  grep -q 'reply --no-footer' "$P"
  grep -q 'bash "\$L" file --md' "$P"
  ! grep -q 'echo "\${CCXP_LEDGER_FILE:-' "$P"
  ! grep -q 'ccxp-ledger.md' "$P"
}
