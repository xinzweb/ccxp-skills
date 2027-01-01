#!/usr/bin/env bats
# T20261012-109735 / T20261012-373882: the to-task skill + lib stay
# company-neutral and never post. (Renamed from support_neutrality.bats
# when /support -> /to-task.)

load test_helper

# the intake steps: the "From a link" section of task/verbs/new.md (its other sections are the typed path)
function from_a_link() {
  awk '$0 == "## From a link" {on = 1; print; next} /^## / {on = 0} on' "$REPO_ROOT/task/verbs/new.md" \
    >"$BATS_TEST_TMPDIR/from-a-link.md"
  grep -q 'parse-issue-url.sh' "$BATS_TEST_TMPDIR/from-a-link.md"
}

@test "no company-specific literals in the From a link section and _support/" {
  from_a_link
  run grep -rniE 'synx|hashdata|synxdb|xinzweb' "$BATS_TEST_TMPDIR/from-a-link.md" "$REPO_ROOT/_support"
  [ "$status" -eq 1 ]
}

@test "no issue-posting calls in the From a link section and _support/ (intake posts nothing)" {
  from_a_link
  run grep -rnE 'gh(\.sh)? +(issue +(comment|edit|close)|api .*(-X|--method) +(POST|PATCH|PUT)|pr +comment)' \
    "$BATS_TEST_TMPDIR/from-a-link.md" "$REPO_ROOT/_support" --include='*.sh' --include='SKILL.md' --include='from-a-link.md'
  [ "$status" -eq 1 ]
}
