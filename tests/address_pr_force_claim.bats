#!/usr/bin/env bats
# reads-task-notes: scans the whole tree or a task note, so CI runs it on task-note PRs too (tests.yml notes-tests)
# address-pr/scripts/force-claim.sh (T20261215-137322): prepare the forced takeover claim PR, record it on the PR.
# Offline: a throwaway git repo, the real task_claim.sh, stubbed entry gate and gh.

bats_require_minimum_version 1.5.0
load test_helper

FC="$REPO_ROOT/address-pr/scripts/force-claim.sh"
ID=T20000101-000001
HOLDER=cc1-aaaaaaaa:bbbbbbbbbbbbbbbb

setup() {
  umask 077
  isolate_claimant_state
  export CLAUDE_CODE_SESSION_ID=aaaaaaaa-0000-0000-0000-12345678abcd
  REPO="$BATS_TEST_TMPDIR/repo"; mkdir -p "$REPO/dev/TODO"
  git init -q -b main "$REPO"; git_identity "$REPO"
  cat > "$REPO/dev/TODO/$ID-thing.md" <<TASK
---
status: In Progress
estimation: 1
description: a thing
claimed_by: $HOLDER
claimed_role: ccxp
scheduled: 2026-12-14
---

# $ID: a thing
TASK
  git -C "$REPO" add -A; git -C "$REPO" commit -q -m init
  # entry gate stub: EG_RC and EG_JSON; the call is logged
  export LOG="$BATS_TEST_TMPDIR/calls.log"; : > "$LOG"
  export DEFAULT_JSON="{\"number\":7,\"task_id\":\"$ID\",\"verdict\":\"owned:$HOLDER\"}"
  printf '#!/usr/bin/env bash\necho "gate $*" >> "$LOG"\nprintf "%%s\\n" "${EG_JSON-$DEFAULT_JSON}"\nexit "${EG_RC:-13}"\n' > "$BATS_TEST_TMPDIR/gate.sh"
  export ENTRY_GATE_SH="$BATS_TEST_TMPDIR/gate.sh"
  # gh stub for record: a PR body file, edits logged
  export PRBODY="$BATS_TEST_TMPDIR/prbody"; printf 'Original body.\n' > "$PRBODY"
  cat > "$BATS_TEST_TMPDIR/gh-sh.sh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$LOG"
case "$1 $2" in
  "pr view") cat "$PRBODY" ;;
  "pr edit") shift 2; while [ $# -gt 0 ]; do [ "$1" = --body-file ] && cp "$2" "$PRBODY"; shift; done ;;
  *) exit 97 ;;
esac
GH
  export GH_SH="$BATS_TEST_TMPDIR/gh-sh.sh"
  touch "$BATS_TEST_TMPDIR/gh-sh.sh"; chmod +x "$BATS_TEST_TMPDIR/gh-sh.sh"
}

prep() { ( cd "$REPO" && run --separate-stderr bash "$FC" prepare 7 "${1:-$HOLDER}" ); }
run_prep() { cd "$REPO" && run --separate-stderr bash "$FC" prepare 7 "${1:-$HOLDER}"; }

@test "prepare: re-runs the gate with the typed holder, cuts the claim branch and commits a forced takeover of only the task file" {
  run_prep
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  grep -qx "gate 7 --force-claim=$HOLDER" "$LOG"
  [ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" = t20000101-000001-claim ]
  [ "$(git -C "$REPO" diff --name-only HEAD~1)" = "dev/TODO/$ID-thing.md" ]
  f="$REPO/dev/TODO/$ID-thing.md"
  grep -q "^claimed_takeover_from: $HOLDER$" "$f"
  ! grep -q "^claimed_by: $HOLDER$" "$f"
  [ "$(git -C "$REPO" log -1 --format=%s)" = "docs(claim): claim $ID (FORCED takeover from $HOLDER)" ]
  [ "$(git -C "$REPO" log -1 --format=%B | grep -c 'Claim forced by owner')" = 1 ]
  [ -z "$(git -C "$REPO" status --porcelain)" ]
}

@test "prepare: prints the branch, task, holder and a body file that records the forced claim" {
  run_prep
  [ "$(jq -r .branch <<<"$output")" = t20000101-000001-claim ]
  [ "$(jq -r .task_id <<<"$output")" = "$ID" ]
  [ "$(jq -r .holder <<<"$output")" = "$HOLDER" ]
  body="$(jq -r .body_file <<<"$output")"
  grep -q "Claim forced by owner" "$body"
  grep -q "previous holder $HOLDER" "$body"
  grep -q "PR #7" "$body"
  grep -q "Generated with \[Claude Code\]" "$body"
}

@test "prepare: only an exit 13 from the gate proceeds" {
  local rc
  for rc in 0 10 12 20 21 22 23 2; do
    EG_RC=$rc run_prep
    [ "$status" -ne 0 ] || { echo "gate $rc proceeded"; return 1; }
    [ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" = main ]
  done
}

@test "prepare: a gate that names another task, or no task, is refused" {
  EG_JSON='{"number":7,"task_id":"","verdict":"owned:x"}' run_prep; [ "$status" -ne 0 ]
  EG_JSON='' run_prep; [ "$status" -ne 0 ]
  EG_JSON='not json' run_prep; [ "$status" -ne 0 ]
}

@test "prepare: a dirty tree, an existing claim branch, a stale local claim or a missing task file stop it" {
  echo x >> "$REPO/dev/TODO/$ID-thing.md"
  run_prep; [ "$status" -ne 0 ]; [[ "$stderr" == *clean* ]]
  git -C "$REPO" checkout -q -- .
  git -C "$REPO" branch t20000101-000001-claim
  run_prep; [ "$status" -ne 0 ]
  git -C "$REPO" branch -q -D t20000101-000001-claim
  sed -i.bak "s/^claimed_by: .*/claimed_by: cc1-cccccccc:dddddddddddddddd/" "$REPO/dev/TODO/$ID-thing.md"; rm -f "$REPO/dev/TODO/$ID-thing.md.bak"
  git -C "$REPO" commit -qam "other holder"
  run_prep; [ "$status" -ne 0 ]; [[ "$stderr" == *"holds"* || "$stderr" == *"claimed_by"* ]]
  git -C "$REPO" rm -q "dev/TODO/$ID-thing.md"; git -C "$REPO" commit -qm gone
  run_prep; [ "$status" -ne 0 ]
  [ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" = main ]
}

@test "prepare: a clone behind origin/main is refused" {
  git clone -q --bare "$REPO" "$BATS_TEST_TMPDIR/origin.git"
  git -C "$REPO" remote add origin "$BATS_TEST_TMPDIR/origin.git"; git -C "$REPO" fetch -q origin
  git -C "$REPO" branch -q --set-upstream-to=origin/main main
  other="$BATS_TEST_TMPDIR/other"; git clone -q "$BATS_TEST_TMPDIR/origin.git" "$other"; git_identity "$other"
  git -C "$other" commit -q --allow-empty -m ahead; git -C "$other" push -q origin main
  run_prep; [ "$status" -ne 0 ]; [[ "$stderr" == *"behind"* || "$stderr" == *"fresh"* ]]
}

@test "prepare: a hand-assigned name with a space is taken over (the gate compares without whitespace)" {
  sed -i.bak "s/^claimed_by: .*/claimed_by: Shine Zhang/" "$REPO/dev/TODO/$ID-thing.md"; rm -f "$REPO/dev/TODO/$ID-thing.md.bak"
  git -C "$REPO" commit -qam "hand assigned"
  EG_JSON="{\"number\":7,\"task_id\":\"$ID\",\"verdict\":\"owned:ShineZhang\"}" run_prep "Shine Zhang"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  grep -q "^claimed_takeover_from: Shine Zhang$" "$REPO/dev/TODO/$ID-thing.md"
  [ "$(git -C "$REPO" log -1 --format=%s)" = "docs(claim): claim $ID (FORCED takeover from Shine Zhang)" ]
}

@test "prepare: a failed takeover leaves the clone on main, clean, with no claim branch" {
  printf '#!/usr/bin/env bash\ncase "$1" in read) printf "In Progress\\t%%s\\n" "$HOLDER" ;; acquire) echo "taken-over:somebody-else" ;; esac\n' > "$BATS_TEST_TMPDIR/tc.sh"
  export HOLDER TASK_CLAIM_SH="$BATS_TEST_TMPDIR/tc.sh"
  run_prep
  [ "$status" -ne 0 ] || { echo "ran: $output"; return 1; }; [[ "$stderr" == *"unexpected takeover"* ]] || { echo "stderr: $stderr"; return 1; }
  [ "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" = main ]
  [ -z "$(git -C "$REPO" status --porcelain)" ]
  ! git -C "$REPO" rev-parse --verify -q refs/heads/t20000101-000001-claim
}

@test "prepare: a failed takeover from a detached HEAD puts HEAD back and leaves no claim branch" {
  git -C "$REPO" checkout -q --detach
  before="$(git -C "$REPO" rev-parse HEAD)"
  printf '#!/usr/bin/env bash\ncase "$1" in read) printf "In Progress\\t%%s\\n" "$HOLDER" ;; acquire) echo "dirty" >> "dev/TODO/$ID-thing.md"; echo "taken-over:somebody-else" ;; esac\n' > "$BATS_TEST_TMPDIR/tc.sh"
  export HOLDER ID TASK_CLAIM_SH="$BATS_TEST_TMPDIR/tc.sh"
  run_prep
  [ "$status" -ne 0 ]
  [ "$(git -C "$REPO" rev-parse HEAD)" = "$before" ]
  [ -z "$(git -C "$REPO" status --porcelain)" ]
  ! git -C "$REPO" rev-parse --verify -q refs/heads/t20000101-000001-claim
}

@test "prepare: a local commit ahead of origin/main is refused (the claim PR must be only the claim)" {
  git clone -q --bare "$REPO" "$BATS_TEST_TMPDIR/origin.git"
  git -C "$REPO" remote add origin "$BATS_TEST_TMPDIR/origin.git"; git -C "$REPO" fetch -q origin
  git -C "$REPO" commit -q --allow-empty -m "local only"
  run_prep; [ "$status" -ne 0 ]; [[ "$stderr" == *"origin/main"* ]]
}

@test "prepare: bad arguments are usage errors (2)" {
  cd "$REPO"
  run --separate-stderr bash "$FC" prepare; [ "$status" -eq 2 ]
  run --separate-stderr bash "$FC" prepare abc "$HOLDER"; [ "$status" -eq 2 ]
  run --separate-stderr bash "$FC" prepare 7; [ "$status" -eq 2 ]
  run --separate-stderr bash "$FC" nope; [ "$status" -eq 2 ]
}

@test "record: appends the forced-claim line and the claim PR link to the PR body, once" {
  run --separate-stderr bash "$FC" record 7 https://github.com/acme/repo/pull/9 "$HOLDER"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  grep -q "^Original body.$" "$PRBODY"
  grep -q "Claim forced by owner" "$PRBODY"
  grep -q "previous holder $HOLDER" "$PRBODY"
  grep -q "https://github.com/acme/repo/pull/9" "$PRBODY"
  before="$(cat "$PRBODY")"
  run --separate-stderr bash "$FC" record 7 https://github.com/acme/repo/pull/9 "$HOLDER"
  [ "$status" -eq 0 ]
  [ "$(cat "$PRBODY")" = "$before" ]
  [ "$(grep -c 'pr edit' "$LOG")" = 1 ]
}

@test "record: needs a PR number and a claim PR URL; an unreadable PR body edits nothing" {
  run --separate-stderr bash "$FC" record 7 not-a-url "$HOLDER"; [ "$status" -eq 2 ]
  run --separate-stderr bash "$FC" record x https://github.com/acme/repo/pull/9 "$HOLDER"; [ "$status" -eq 2 ]
  : > "$LOG"
  printf '#!/usr/bin/env bash\necho "gh $*" >> "$LOG"\nexit 1\n' > "$BATS_TEST_TMPDIR/gh-sh.sh"
  run --separate-stderr bash "$FC" record 7 https://github.com/acme/repo/pull/9 "$HOLDER"
  [ "$status" -ne 0 ]; refute_calls "$LOG" 'pr edit'
}

@test "force-claim.sh is the only script that takes over a claim by force" {
  # the one place a forced takeover is written; docs and tests apart, no other file does it
  run bash -c "cd '$REPO_ROOT' && grep -rIl -E 'task_claim\\.sh.*acquire.*--force\\b|acquire[^|;&]*--force( |\$|;)' --include='*.sh' . | grep -v -E '^\\./(tests/|_session/task_claim\\.sh)' | sort"
  [ "$output" = "./address-pr/scripts/force-claim.sh" ]
}
