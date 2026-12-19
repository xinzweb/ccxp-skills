#!/usr/bin/env bats
# Tests for `autopilot-state.sh verify` (T20261218-257146, design T20261218-385153 option B, Q4):
# a MERGED: line counts only when verify-delivery.sh passes; a failed check records stalled (a
# NEEDS-ATTENTION line, never merged); an unverifiable line is not upgraded. Fake gh and a local
# bare origin stand in for GitHub.

load test_helper
SCRIPT="$REPO_ROOT/autopilot/scripts/autopilot-state.sh"

setup() {
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/state.json"
  export AUTOPILOT_CONFIG_FILE="$BATS_TEST_TMPDIR/config.json"
  export AUTOPILOT_TODAY="2026-10-28" AUTOPILOT_NOW="2026-10-28T10:00:00Z"
  unset SLACK_WEBHOOK_URL SLACK_WEBHOOK_URL_DEV
  export AUTOPILOT_SLACK_SEND="$BATS_TEST_TMPDIR/no-such-sender.sh"
  W="$BATS_TEST_TMPDIR"
  git init -q --bare "$W/origin.git"
  git clone -q "$W/origin.git" "$W/clone" 2>/dev/null
  git -C "$W/clone" config user.email t@t.t; git -C "$W/clone" config user.name t
  git -C "$W/clone" checkout -q -b main
  echo a > "$W/clone/a"; git -C "$W/clone" add -A; git -C "$W/clone" commit -qm one
  SHA=$(git -C "$W/clone" rev-parse HEAD)
  git -C "$W/clone" push -q origin main 2>/dev/null; git -C "$W/clone" fetch -q origin
  mkdir -p "$W/bin" "$W/gh"
  cat > "$W/bin/gh" <<'GH'
#!/usr/bin/env bash
d="$(dirname "$0")/../gh"
if [[ "$1 $2" == "pr view" ]]; then f="$d/pr-$3.json"; [[ -f "$f" ]] && { cat "$f"; exit 0; }; exit 1; fi
if [[ "$1 $2" == "pr list" ]]; then
  b=""; while [[ $# -gt 0 ]]; do [[ "$1" == --head ]] && b="$2"; shift; done
  f="$d/list-${b//\//_}.json"; [[ -f "$f" ]] && cat "$f" || echo '[]'; exit 0
fi
exit 1
GH
  chmod +x "$W/bin/gh"; export PATH="$W/bin:$PATH"
}

_ap() { bash "$SCRIPT" "$@"; }
pr_json() { printf '{"state":"%s","mergeCommit":{"oid":"%s"},"headRefName":"%s"}\n' "$2" "$3" "$4" > "$W/gh/pr-$1.json"; }
verify() { printf '%s\n' "$@" > "$W/report.txt"; run bash "$SCRIPT" verify "$W/report.txt" --clone "$W/clone"; }

@test "verify: a MERGED line whose PR is merged on origin/main passes through and classifies merged" {
  pr_json 7 MERGED "$SHA" t9111111-x
  verify 'MERGED: T20261218-111111 (a) — PR #7'
  [ "$status" -eq 0 ]
  [[ "$output" == *"MERGED: T20261218-111111 (a) — PR #7"* ]]
  printf '%s\n' "$output" > "$W/out.txt"
  run _ap classify "$W/out.txt"; [ "$output" = "progress 1 T20261218-111111 -" ]
}

@test "verify: a MERGED line whose PR is still open records stalled, never merged" {
  pr_json 8 OPEN "" t9111111-x
  verify 'MERGED: T20261218-111111 (a) — PR #8'
  [ "$status" -eq 0 ]
  [[ "$output" != *"MERGED:"* ]]
  [[ "$output" == *"NEEDS-ATTENTION: T20261218-111111"*"delivery check failed"* ]]
  printf '%s\n' "$output" > "$W/out.txt"
  run _ap classify "$W/out.txt"; [[ "$output" == "bottomed 0 "* ]]
  run _ap plan "$W/out.txt"; [[ "$output" == *"T20261218-111111"$'\t'"stalled"* ]]
}

@test "verify: a MERGED line closed without merging, or merge commit off main, is stalled" {
  pr_json 9 CLOSED "" t9-x
  verify 'MERGED: T20261218-111111 (a) — PR #9'
  [[ "$output" != *"MERGED:"* ]]; [[ "$output" == *"NEEDS-ATTENTION: T20261218-111111"* ]]
  pr_json 10 MERGED 1111111111111111111111111111111111111111 t9-y
  verify 'MERGED: T20261218-111111 (a) — PR #10'
  [[ "$output" != *"MERGED:"* ]]; [[ "$output" == *"NEEDS-ATTENTION: T20261218-111111"* ]]
}

@test "verify: a MERGED line naming no PR is unverifiable and is not upgraded to merged" {
  verify 'MERGED: T20261218-111111 (a) — landed'
  [ "$status" -eq 0 ]
  [[ "$output" != *"MERGED:"* ]]
  [[ "$output" == *"NEEDS-ATTENTION: T20261218-111111"*"delivery not verified"* ]]
}

@test "verify: unreadable gh leaves a MERGED line unverified, not merged" {
  verify 'MERGED: T20261218-111111 (a) — PR #99'
  [[ "$output" != *"MERGED:"* ]]
  [[ "$output" == *"delivery not verified"* ]]
}

@test "verify: a claim PR left open fails the cycle, MERGED or ADVANCED" {
  pr_json 7 MERGED "$SHA" t9111111-x
  echo '[{"number":5}]' > "$W/gh/list-t20261218-111111-claim.json"
  verify 'MERGED: T20261218-111111 (a) — PR #7'
  [[ "$output" != *"MERGED:"* ]]; [[ "$output" == *"claim PR"* ]]
  verify 'ADVANCED: T20261218-111111 — design PR merged'
  [[ "$output" != *"ADVANCED:"* ]]; [[ "$output" == *"NEEDS-ATTENTION: T20261218-111111"*"claim PR"* ]]
}

@test "verify: ADVANCED, STUCK and other lines pass through unchanged, never upgraded" {
  verify 'ADVANCED: T20261218-111111 — split landed' 'STUCK: ci red — last task T20261218-222222 (s)' 'WAITING: pr 3'
  [ "$status" -eq 0 ]
  [[ "$output" == *"ADVANCED: T20261218-111111 — split landed"* ]]
  [[ "$output" == *"STUCK: ci red — last task T20261218-222222 (s)"* ]]
  [[ "$output" == *"WAITING: pr 3"* ]]
  [[ "$output" != *"MERGED:"* ]]
}

@test "verify: one failing MERGED line among two keeps the verified one and the merged count honest" {
  pr_json 7 MERGED "$SHA" t9111111-x
  pr_json 8 OPEN "" t9-y
  verify 'MERGED: T20261218-111111 (a) — PR #7' 'MERGED: T20261218-222222 (b) — PR #8'
  printf '%s\n' "$output" > "$W/out.txt"
  run _ap classify "$W/out.txt"; [ "$output" = "progress 1 T20261218-111111 -" ]
}

@test "verify: a credential-like line is stalled and never echoed" {
  local c="gh"; c+="p_abcdefghijklmnop1234"
  verify "MERGED: T20261218-111111 (a) — PR #7 token=$c"
  [[ "$output" != *"$c"* ]]; [[ "$output" != *"MERGED:"* ]]
}

@test "verify: usage errors exit 2" {
  run bash "$SCRIPT" verify; [ "$status" -eq 2 ]
  run bash "$SCRIPT" verify "$W/nope.txt"; [ "$status" -eq 2 ]
}

@test "SKILL.md: Phase 4 runs verify before classify and record" {
  run grep -n 'autopilot-state.sh verify' "$REPO_ROOT/autopilot/SKILL.md"; [ "$status" -eq 0 ]
}
