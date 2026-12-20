#!/usr/bin/env bats
# T20260929-128287: the $CHANGED_MD lint recipe must pass every changed file as its own
# argv entry (zsh does not word-split unquoted expansions). The recipe now lives in
# ccxp/scripts/lint-changed-md.sh (T20261212-247805), which passes an array to lint-docs.sh;
# its argv cases are in tests/ccxp_lint_changed_md.bats. This file keeps the guard that no
# bare unquoted $CHANGED_MD expansion comes back.

load test_helper

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

@test "no bare unquoted \$CHANGED_MD expansion feeds a command in SKILL.md or scripts" {
  run grep -nE '[^"{]\$CHANGED_MD( |$)' "$REPO_ROOT/ccxp/SKILL.md" "$REPO_ROOT/ccxp/scripts/reclaim-sweep-pr.sh" "$REPO_ROOT/pr/verbs/land.md"
  [ "$status" -ne 0 ] || { echo "$output"; false; }
}
