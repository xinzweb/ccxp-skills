#!/usr/bin/env bats
# Per-session isolation, sub-task 6 persona (T20261212-295745): text/structure checks only, no ledger or profile touched.

load test_helper
setup() { P="$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"; }

@test "persona: the start and finish lines carry CCXP_LEDGER_FILE=<abs path>" {
  grep -q 'CCXP_LEDGER_FILE=<abs path of THIS session.s ledger.json, from `bash "\$L" file`> bash "\$L" start <n>' "$P"
  grep -q 'CCXP_LEDGER_FILE=<the same abs path> bash "\$L" finish <n>' "$P"
}

@test "persona: the Ledger: footer path comes from `file --md`, not a hardcoded profile path" {
  grep -q 'bash "\$L" file --md' "$P"
  ! grep -q 'echo "\${CCXP_LEDGER_FILE:-' "$P"
  ! grep -q 'ccxp-ledger.md' "$P"
}
