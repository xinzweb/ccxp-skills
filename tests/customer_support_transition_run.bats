#!/usr/bin/env bats
# transition.sh additions for `run` (T20261211-242009): `triage --no-task-comment`
# and the hidden `<!-- cs-delivered -->` marker on `deliver`. Mocked gh/curl only;
# no real issue is touched.

load test_helper
setup() {
  SCRIPT="$REPO_ROOT/customer-support/scripts/transition.sh"
  cd "$BATS_TEST_TMPDIR"
  cat > gh-stub.sh <<'STUB'
#!/usr/bin/env bash
echo "$*" >> gh-calls.log
if [[ "$*" == *"--json labels"* ]]; then
  echo "{\"labels\":[{\"name\":\"$GH_STUB_LABEL\"}]}"
fi
if [[ "$1 $2" == "issue comment" ]]; then
  printf '%s\n----\n' "${@: -1}" >> body.log
fi
STUB
  chmod +x gh-stub.sh
  cat > curl-stub.sh <<'STUB'
#!/usr/bin/env bash
echo -n "200"
STUB
  chmod +x curl-stub.sh
}

@test "triage --task --no-task-comment: label moves, NO comment, task never resolved" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --task acme/x#T20261211-242009 --no-task-comment
  [ "$status" -eq 0 ]
  run cat gh-calls.log
  [[ "$output" == *"--add-label status:triaged"* ]]
  [[ "$output" != *"issue comment"* ]]
  [[ "$output" != *"api"* ]]
}

@test "triage --no-task-comment alone also just moves the label" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --no-task-comment
  [ "$status" -eq 0 ]
  run cat gh-calls.log
  [[ "$output" == *"--add-label status:triaged"* ]]
  [[ "$output" != *"issue comment"* ]]
}

@test "triage with an unknown flag exits 2 and writes nothing" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --frobnicate
  [ "$status" -eq 2 ]
  [[ "$(cat gh-calls.log 2>/dev/null)" != *"--add-label"* ]]
}

@test "deliver --urls: posts the hidden cs-delivered marker before the label moves" {
  run env GH_STUB_LABEL=status:in-progress CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    CS_CURL="$BATS_TEST_TMPDIR/curl-stub.sh" \
    bash "$SCRIPT" deliver acme/synxdb-support 5 --urls "https://example.test/pkg.rpm"
  [ "$status" -eq 0 ]
  grep -q '<!-- cs-delivered -->' body.log
  c=$(grep -n 'issue comment' gh-calls.log | head -1 | cut -d: -f1)
  l=$(grep -n -- '--add-label status:delivered' gh-calls.log | head -1 | cut -d: -f1)
  [ "$c" -lt "$l" ]
}

@test "deliver --urls with a non-verifying URL: no marker comment, no label" {
  cat > curl-stub.sh <<'STUB'
#!/usr/bin/env bash
echo -n "404"
STUB
  run env GH_STUB_LABEL=status:in-progress CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    CS_CURL="$BATS_TEST_TMPDIR/curl-stub.sh" \
    bash "$SCRIPT" deliver acme/synxdb-support 5 --urls "https://example.test/never.rpm"
  [ "$status" -ne 0 ]
  [[ "$(cat gh-calls.log)" != *"issue comment"* ]]
  [[ "$(cat gh-calls.log)" != *"--add-label"* ]]
}

@test "deliver from a not-in-progress state (premature-deliver timeline): refused, no marker" {
  run env GH_STUB_LABEL=status:triaged CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    CS_CURL="$BATS_TEST_TMPDIR/curl-stub.sh" \
    bash "$SCRIPT" deliver acme/synxdb-support 5 --urls "https://example.test/pkg.rpm"
  [ "$status" -ne 0 ]
  [[ "$(cat gh-calls.log)" != *"issue comment"* ]]
  [[ "$(cat gh-calls.log)" != *"status:delivered"* ]]
}

@test "triage --task alone (default): label moves, NO comment, task never resolved (T20261028-392844)" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --task acme/x#T20261028-392844
  [ "$status" -eq 0 ]
  run cat gh-calls.log
  [[ "$output" == *"--add-label status:triaged"* ]]
  [[ "$output" != *"issue comment"* ]]
  [[ "$output" != *"api"* ]]
  [ ! -e body.log ]
}

@test "triage --task --task-comment --no-task-comment: no comment (no-task-comment wins)" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --task acme/x#T20261028-392844 --task-comment --no-task-comment
  [ "$status" -eq 0 ]
  run cat gh-calls.log
  [[ "$output" != *"issue comment"* ]]
  [[ "$output" == *"--add-label status:triaged"* ]]
}

@test "triage --task-comment without --task exits 2 and writes nothing" {
  run env GH_STUB_LABEL=status:new CS_GH="$BATS_TEST_TMPDIR/gh-stub.sh" \
    bash "$SCRIPT" triage acme/synxdb-support 5 --task-comment
  [ "$status" -eq 2 ]
  [ ! -e gh-calls.log ] || ! grep -q -- "--add-label" gh-calls.log
}
