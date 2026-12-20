#!/usr/bin/env bats
# Drift guard: the rule ids hooks/secret-guard.py mirrors must exist in the hub
# repo's scripts/lint-secret-handling.sh header (vendored in
# tests/fixtures/lint-secret-handling.header, refreshed by hand when the hub
# script's rule ids change).

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "every rule id the hook mirrors exists in the lint header" {
  ids=$(python3 -I -c '
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r"RULE_IDS = \(([^)]*)\)", src)
print(" ".join(re.findall(r"\"([a-z-]+)\"", m.group(1))))
' "$REPO_ROOT/hooks/secret-guard.py")
  [ -n "$ids" ]
  for id in $ids; do
    run grep -E "^#[[:space:]]+${id}( |$)" "$REPO_ROOT/tests/fixtures/lint-secret-handling.header"
    [ "$status" -eq 0 ] || { echo "rule id missing from lint header: $id"; return 1; }
  done
}

@test "hook docstring lists exactly the RULE_IDS" {
  for id in token-literal cmdline-secret echo-secret env-dump set-x-secret; do
    run grep -c "^  $id " "$REPO_ROOT/hooks/secret-guard.py"
    [ "$output" = 1 ] || { echo "docstring entry missing: $id"; return 1; }
  done
}

@test "analyze(): pat false positive and heredoc gap (direct)" {
  run python3 -I -c '
import importlib.util, sys
s = importlib.util.spec_from_file_location("g", sys.argv[1]); g = importlib.util.module_from_spec(s); s.loader.exec_module(g)
assert g.analyze("for pat in a; do echo \"$pat\"; done") == []
assert [r for r, _ in g.analyze("echo \"$GH_PAT\"")] == ["echo-secret"]
assert [r for r, _ in g.analyze("cat > s.sh <<EOF\necho \"$GH_TOKEN\"\nEOF\nbash s.sh")] == ["echo-secret"]
assert g.analyze("cat > s.sh <<EOF\necho hi\nEOF\nbash s.sh") == []
' "$REPO_ROOT/hooks/secret-guard.py"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the no-workaround line is in the standing rules and job prompt doc; the persona points at the rules file" {
  grep -qF "standing-rules.md" "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  for f in agent-pairing/standing-rules.md agent-pairing/job-prompt.md; do
    grep -qF "If a safety check blocks a command, stop that approach and report it" "$REPO_ROOT/$f" || { echo "missing in $f"; return 1; }
  done
}
