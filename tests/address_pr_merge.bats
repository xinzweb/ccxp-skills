#!/usr/bin/env bats
# address-pr/scripts/merge.sh and keep-branch.sh — merge only behind a passing
# pre-merge-check.sh, pinned to the reviewed sha for a trusted author or a claim
# takeover, and never delete a head that must survive. Offline: stubbed gates and
# tests/address_pr_gh_repo.bash.

load test_helper
load address_pr_gh_repo
bats_require_minimum_version 1.5.0

MERGE="$REPO_ROOT/address-pr/scripts/merge.sh"
KEEP="$REPO_ROOT/address-pr/scripts/keep-branch.sh"
SHA=1111111111111111111111111111111111111111
OTHER=2222222222222222222222222222222222222222
BOT=app/synx-build-pipeline-bot

setup() {
  fake_repo_gh
  export GATE_LOG="$BATS_TEST_TMPDIR/gate.log"; : > "$GATE_LOG"
  printf '#!/usr/bin/env bash\necho "gate $*" >> "$GATE_LOG"\nexit "${GATE_RC:-0}"\n' > "$BATS_TEST_TMPDIR/gate.sh"
  printf '#!/usr/bin/env bash\necho "support $* nocommits=${SESSION_PR_TASK_ID_NO_COMMITS:-0}" >> "$GATE_LOG"\nexit "${SUPPORT_RC:-0}"\n' > "$BATS_TEST_TMPDIR/support.sh"
  printf '#!/usr/bin/env bash\necho "entry $*" >> "$GATE_LOG"\nprintf "%%s\\n" "${EG_JSON:-}"\nexit "${EG_RC:-0}"\n' > "$BATS_TEST_TMPDIR/entry.sh"
  export SUPPORT_GATE_SH="$BATS_TEST_TMPDIR/support.sh" PRE_MERGE_CHECK_SH="$BATS_TEST_TMPDIR/gate.sh"
  export ENTRY_GATE_SH="$BATS_TEST_TMPDIR/entry.sh"
  printf '#!/usr/bin/env bash\necho "review $*" >> "$GATE_LOG"\nprintf "%%s\\n" "${REVIEW_SAYS-clean %s}"\nexit "${REVIEW_RC:-0}"\n' "$SHA" > "$BATS_TEST_TMPDIR/review.sh"
  export REVIEW_STATE_SH="$BATS_TEST_TMPDIR/review.sh"
  pr me t20000101-000001-thing
}

# pr <author> <head-ref> [rollup-json] [cross-repo]
pr() {
  jq -n --arg a "$1" --arg h "$2" --arg s "$SHA" --argjson r "${3:-[{\"conclusion\":\"SUCCESS\"\}]}" --argjson x "${4:-false}" \
    '{isDraft:false,labels:[],title:"t",body:"b",author:{login:$a},headRefName:$h,headRefOid:$s,isCrossRepository:$x,statusCheckRollup:$r}' > "$RFX/pr.json"
}
protected() { printf '{"protected":%s}\n' "$2" > "$RFX/branches/${1//\//%2F}.json"; }
autodelete() { echo "{\"nameWithOwner\":\"acme/repo\",\"defaultBranchRef\":{\"name\":\"main\"},\"deleteBranchOnMerge\":$1}" > "$RFX/repo.json"; }
admit() { export EG_JSON="{\"head_sha\":\"${2:-$SHA}\",\"admitted\":\"$1\"}"; }
merge() { run --separate-stderr bash "$MERGE" "$@"; }
# every merge is pinned to the reviewed head
merged_with() { grep -x "pr merge $1 --match-head-commit $SHA" "$RGH_LOG"; }
not_merged() { [ "$status" -eq 30 ] && refute_calls "$RGH_LOG" '^pr merge'; }

# --- the hard gates ---------------------------------------------------------

@test "gate passes: own ordinary branch merges with rebase and delete-branch" {
  protected t20000101-000001-thing false
  merge 7
  [ "$status" -eq 0 ]; merged_with '7 --rebase --delete-branch'
  assert_calls "$GATE_LOG" '^entry 7$'   # asked only whether a diff-bound admit needs the pin
  assert_calls "$GATE_LOG" '^review 7 --verdict$'
}

@test "gate passes with --auto: arms auto-merge" {
  protected t20000101-000001-thing false
  merge 7 --auto
  [ "$status" -eq 0 ]; merged_with '7 --auto --rebase --delete-branch'
}

@test "gate fails: exit 30 and gh pr merge is never called" {
  GATE_RC=1 merge 7; not_merged
  GATE_RC=1 merge 7 --auto; not_merged
}

@test "support gate fails: exit 30, no merge" {
  SUPPORT_RC=1 merge 7; not_merged
}

@test "gh merge failure propagates its exit code" {
  protected t20000101-000001-thing false
  RGH_MERGE_RC=5 merge 7
  [ "$status" -eq 5 ]
}

@test "usage errors exit 2 without running the gate" {
  merge; [ "$status" -eq 2 ]
  merge abc; [ "$status" -eq 2 ]
  merge 7 --force; [ "$status" -eq 2 ]
  merge 7 --match-head; [ "$status" -eq 2 ]
  merge 7 --match-head abc123; [ "$status" -eq 2 ]
  merge 7 --auto --auto; [ "$status" -eq 2 ]
  [ ! -s "$GATE_LOG" ]
}

@test "an unreadable PR is not merged" {
  RGH_FAIL='^pr view' merge 7
  [ "$status" -eq 32 ]; refute_calls "$RGH_LOG" '^pr merge'   # the hold gate cannot read it: fail closed
}

@test "a draft PR is not merged (hold gate, exit 31)" {
  jq '.isDraft = true' "$RFX/pr.json" > "$RFX/pr2.json" && mv "$RFX/pr2.json" "$RFX/pr.json"
  merge 7
  [ "$status" -eq 31 ]; refute_calls "$RGH_LOG" '^pr merge'; [ ! -s "$GATE_LOG" ]
}

# --- branch clean-up --------------------------------------------------------

@test "keep-branch: release names, the default branch, protected and unreadable heads are kept" {
  local ref
  for ref in release release/1.0 releases/2 rel-3 RELEASE_4 Release.5; do
    protected "$ref" false
    run --separate-stderr bash "$KEEP" "$ref"
    [ "$status" -eq 0 ] && [ "$output" = release-name ] || { echo "$ref: $status $output"; return 1; }
  done
  run bash "$KEEP" main; [ "$status" -eq 0 ]; [ "$output" = default ]
  protected stable/2.x true
  run bash "$KEEP" stable/2.x; [ "$status" -eq 0 ]; [ "$output" = protected ]
  run bash "$KEEP" no-fixture; [ "$status" -eq 0 ]; [ "$output" = unreadable ]
  echo '{}' > "$RFX/branches/odd.json"
  run bash "$KEEP" odd; [ "$status" -eq 0 ]; [ "$output" = unreadable ]
  run bash "$KEEP" ''; [ "$status" -eq 0 ]; [ "$output" = unreadable ]
  RGH_FAIL='^repo view' run bash "$KEEP" feature; [ "$status" -eq 0 ]; [ "$output" = unreadable ]
}

@test "keep-branch: ordinary branches may be deleted" {
  local ref
  for ref in t20000101-000001-thing released-fix relative/x fix/release; do
    protected "$ref" false
    run bash "$KEEP" "$ref"
    [ "$status" -eq 1 ] || { echo "$ref: $status $output"; return 1; }
  done
}

@test "own PR with a release, default, protected or unreadable head merges without delete-branch" {
  protected release/1.0 false; protected stable true
  local ref
  for ref in release/1.0 main stable no-fixture; do
    pr me "$ref"; : > "$RGH_LOG"
    merge 7
    [ "$status" -eq 0 ] || { echo "$ref: $status $stderr"; return 1; }
    merged_with '7 --rebase' || { echo "$ref: $(cat "$RGH_LOG")"; return 1; }
  done
}

@test "auto-delete on: a kept head that GitHub would delete stops the merge" {
  protected release/1.0 false
  pr me release/1.0
  autodelete true; merge 7; not_merged; [[ "$stderr" == *"NEEDS INPUT"* ]]
  autodelete null; merge 7; not_merged
  pr me no-fixture; autodelete true; merge 7; not_merged
  pr "$BOT" release/1.0; admit "trusted-author:x"; merge 7 --match-head "$SHA"; not_merged
}

@test "auto-delete on: protected, default, ordinary and fork heads still merge" {
  autodelete true
  protected release/1.0 true; pr me release/1.0; merge 7; [ "$status" -eq 0 ]
  pr me main; merge 7; [ "$status" -eq 0 ]
  protected topic false; pr me topic; merge 7; [ "$status" -eq 0 ]; merged_with '7 --rebase --delete-branch'
  pr me release/9 '[]' true; : > "$RGH_LOG"; merge 7; [ "$status" -eq 0 ]; merged_with '7 --rebase'
}

@test "auto-delete on: any unprotected head of a trusted author stops the merge, whatever its name" {
  autodelete true; admit "trusted-author:x"
  local ref
  for ref in stable/2.x v4.x bot/topic; do
    protected "$ref" false; pr "$BOT" "$ref"
    merge 7 --match-head "$SHA"; not_merged || { echo "$ref merged"; return 1; }
    [[ "$stderr" == *"NEEDS INPUT"* ]]
  done
  protected stable/2.x true; pr "$BOT" stable/2.x; merge 7 --match-head "$SHA"; [ "$status" -eq 0 ]
  pr "$BOT" bot/topic '' true; merge 7 --match-head "$SHA"; [ "$status" -eq 0 ]
}

# --- claim takeover (own PR, pinned) ----------------------------------------

@test "--match-head re-runs the entry gate and pins the merge to the sha" {
  protected t20000101-000001-thing false
  admit claim-takeover; EG_RC=12 merge 7 --match-head "$SHA"
  [ "$status" -eq 0 ]; merged_with "7 --rebase --delete-branch"
  assert_calls "$GATE_LOG" '^entry 7$'
}

@test "--match-head: a gate that no longer proceeds, or another head, stops the merge" {
  local rc
  admit claim-takeover
  for rc in 1 2 10 11 20 21 22; do EG_RC=$rc merge 7 --match-head "$SHA"; not_merged; done
  admit claim-takeover "$OTHER"; EG_RC=12 merge 7 --match-head "$SHA"; not_merged
  EG_JSON= merge 7 --match-head "$SHA"; not_merged
}

# --- the admits that depend on the diff need the pin (T20261217-307599) ---------

@test "claim-only, claim-in-pr, parked-docs-only, close-dead-clone and claim-takeover: no merge without --match-head" {
  protected t20000101-000001-thing false
  local a
  for a in claim-only claim-only:dead-clone claim-in-pr claim-in-pr:dead-clone docs-dead-holder parked-docs-only close-dead-clone claim-takeover claim-takeover:forced; do
    admit "$a"; merge 7 --auto; not_merged
    [[ "$stderr" == *"--match-head"* ]] || { echo "no hint for $a"; return 1; }
    merge 7; not_merged
  done
}

@test "the same admits merge when pinned to the reviewed head, whatever exit (0 or 12) the gate gives" {
  protected t20000101-000001-thing false
  local a rc
  for a in claim-only claim-only:dead-clone claim-in-pr claim-in-pr:dead-clone docs-dead-holder parked-docs-only close-dead-clone; do
    for rc in 0 12; do
      : > "$RGH_LOG"
      admit "$a"; EG_RC=$rc merge 7 --match-head "$SHA"
      [ "$status" -eq 0 ] || { echo "$a rc $rc: $status"; return 1; }
      merged_with "7 --rebase --delete-branch"
    done
  done
}

@test "a pinned admit stops when the head moved after the gate" {
  local a
  for a in claim-only claim-only:dead-clone claim-in-pr claim-in-pr:dead-clone docs-dead-holder parked-docs-only close-dead-clone; do
    admit "$a" "$OTHER"; EG_RC=0 merge 7 --match-head "$SHA"; not_merged
  done
}

@test "an ordinary admit (gh-user) merges without --match-head; an owned or unreadable task does not" {
  protected t20000101-000001-thing false
  admit gh-user; merge 7; [ "$status" -eq 0 ]
  local rc
  # 21 = owned by another session (T20261231-251909); 1, 2, 127 = the gate itself failed
  for rc in 1 2 13 20 21 22 23 127; do
    : > "$RGH_LOG"; admit gh-user; EG_RC=$rc merge 7
    not_merged || { echo "exit $rc merged"; return 1; }
  done
}

@test "a diff-bound admit is never armed with --auto, even pinned" {
  protected t20000101-000001-thing false
  local a
  for a in claim-only claim-only:dead-clone claim-in-pr claim-in-pr:dead-clone docs-dead-holder parked-docs-only close-dead-clone claim-takeover; do
    : > "$RGH_LOG"; admit "$a"; EG_RC=12 merge 7 --auto --match-head "$SHA"; not_merged
    [[ "$stderr" == *"--auto"* ]] || { echo "no hint for $a"; return 1; }
  done
  admit gh-user; EG_RC=0 merge 7 --auto --match-head "$SHA"; [ "$status" -eq 0 ]
}

# --- --force-claim (T20261215-137322): the same typed value reaches the gate re-run ---

@test "--force-claim=<holder> is passed to the entry gate re-run, and 12 still merges pinned" {
  protected t20000101-000001-thing false
  admit claim-takeover:forced; EG_RC=12 merge 7 --match-head "$SHA" --force-claim=cc1-aaaaaaaa:bbbbbbbbbbbbbbbb
  [ "$status" -eq 0 ]; merged_with "7 --rebase --delete-branch"
  assert_calls "$GATE_LOG" '^entry 7 --force-claim=cc1-aaaaaaaa:bbbbbbbbbbbbbbbb$'
}

@test "without --force-claim the gate is re-run plain, so a forced takeover PR (exit 21 there) is not merged" {
  admit claim-takeover:forced; EG_RC=21 merge 7 --match-head "$SHA"
  not_merged
  assert_calls "$GATE_LOG" '^entry 7$'
  refute_calls "$GATE_LOG" 'force-claim'
}

@test "--force-claim needs a value, --match-head, and is not taken twice" {
  admit claim-takeover:forced
  merge 7 --match-head "$SHA" --force-claim; [ "$status" -eq 2 ]
  merge 7 --force-claim=x; [ "$status" -eq 2 ]
  merge 7 --match-head "$SHA" --force-claim=a --force-claim=b; [ "$status" -eq 2 ]
  refute_calls "$RGH_LOG" '^pr merge'
}

@test "--force-claim does not relax any other gate: a failing hard gate still stops the merge" {
  admit claim-takeover:forced; GATE_RC=1 EG_RC=12 merge 7 --match-head "$SHA" --force-claim=a:b
  not_merged
}

# --- trusted author ---------------------------------------------------------

@test "trusted author: merges pinned, with rebase and never delete-branch" {
  local ref
  protected bot/topic false; protected stable/2.x false
  for ref in bot/topic stable/2.x; do
    pr "$BOT" "$ref"; admit "trusted-author:dev/address-pr-trusted-authors.txt"; : > "$RGH_LOG"
    merge 7 --match-head "$SHA"
    [ "$status" -eq 0 ] || { echo "$status $stderr"; return 1; }
    merged_with "7 --rebase"
  done
}

@test "trusted author: without --match-head, or with --auto, nothing merges" {
  pr "$BOT" bot/topic; admit "trusted-author:x"
  merge 7; not_merged
  merge 7 --auto; not_merged
  merge 7 --auto --match-head "$SHA"; not_merged
}

@test "trusted author: at least one successful check is required" {
  protected bot/topic false; admit "trusted-author:x"
  local r
  for r in '[]' 'null' '[{"conclusion":"SKIPPED"}]' '[{"conclusion":"NEUTRAL"}]' '[{"state":"PENDING"}]'; do
    pr "$BOT" bot/topic "$r"; merge 7 --match-head "$SHA"; not_merged
  done
  pr "$BOT" bot/topic '[{"__typename":"StatusContext","state":"SUCCESS"}]'
  merge 7 --match-head "$SHA"; [ "$status" -eq 0 ]
}

@test "trusted author: a failed or unfinished check beside a successful one stops the merge" {
  protected bot/topic false; admit "trusted-author:x"
  local r
  for r in '{"conclusion":"FAILURE"}' '{"conclusion":"","status":"IN_PROGRESS"}' '{"conclusion":null}' '{"conclusion":"CANCELLED"}' '{"state":"PENDING"}' '{"state":"ERROR"}'; do
    pr "$BOT" bot/topic "[{\"conclusion\":\"SUCCESS\"},$r]"; merge 7 --match-head "$SHA"; not_merged || { echo "$r merged"; return 1; }
  done
  pr "$BOT" bot/topic '[{"conclusion":"SUCCESS"},{"conclusion":"SKIPPED"},{"conclusion":"NEUTRAL"}]'
  merge 7 --match-head "$SHA"; [ "$status" -eq 0 ]
}

@test "trusted author: the checks read must be those of the reviewed head" {
  protected bot/topic false; admit "trusted-author:x" "$OTHER"
  pr "$BOT" bot/topic
  REVIEW_SAYS="clean $OTHER" merge 7 --match-head "$OTHER"; not_merged
}

@test "trusted author: only with our clean review of exactly the reviewed head" {
  protected bot/topic false; pr "$BOT" bot/topic; admit "trusted-author:x"
  local says
  for says in "findings $SHA" "needs-review $SHA" "clean $OTHER" "reviewed $SHA" ""; do
    REVIEW_SAYS="$says" merge 7 --match-head "$SHA"; not_merged || { echo "'$says' merged"; return 1; }
  done
  REVIEW_RC=3 merge 7 --match-head "$SHA"; not_merged
  merge 7 --match-head "$SHA"; [ "$status" -eq 0 ]
  assert_calls "$GATE_LOG" '^review 7 --verdict$'
}

@test "our own PR needs our clean review of its head too (T20261231-251909)" {
  protected t20000101-000001-thing false
  local says
  for says in "findings $SHA" "needs-review $SHA" "clean $OTHER" "reviewed $SHA" ""; do
    REVIEW_SAYS="$says" merge 7; not_merged || { echo "'$says' merged"; return 1; }
    REVIEW_SAYS="$says" merge 7 --auto; not_merged || { echo "'$says' armed"; return 1; }
  done
  REVIEW_RC=3 merge 7; not_merged
  merge 7; [ "$status" -eq 0 ]; merged_with '7 --rebase --delete-branch'
  assert_calls "$GATE_LOG" '^review 7 --verdict$'
}

@test "another author is refused unless the gate says trusted-author" {
  pr "$BOT" bot/topic
  local a
  for a in gh-user claim-takeover ''; do admit "$a"; merge 7 --match-head "$SHA"; not_merged; done
  admit "trusted-author:x"; EG_RC=20 merge 7 --match-head "$SHA"; not_merged
}

@test "an unreadable gh login counts as another author" {
  RGH_FAIL='^api user' merge 7; not_merged
}

@test "the support gate ignores commit headlines for an app author only" {
  protected bot/topic false; protected t20000101-000001-thing false
  pr "$BOT" bot/topic; admit "trusted-author:x"; merge 7 --match-head "$SHA"
  assert_calls "$GATE_LOG" '^support 7 nocommits=1$'
  : > "$GATE_LOG"; pr alice bot/topic; merge 7 --match-head "$SHA"
  assert_calls "$GATE_LOG" '^support 7 nocommits=0$'
  : > "$GATE_LOG"; pr me t20000101-000001-thing; SESSION_PR_TASK_ID_NO_COMMITS=1 merge 7
  assert_calls "$GATE_LOG" '^support 7 nocommits=0$'
}

@test "a list change pushed after admission stops the merge (real entry gate)" {
  unset ENTRY_GATE_SH
  printf '#!/usr/bin/env bash\necho untracked\n' > "$BATS_TEST_TMPDIR/claim.sh"
  printf '#!/usr/bin/env bash\n:\n' > "$BATS_TEST_TMPDIR/taskid.sh"
  export TASK_CLAIM_SH="$BATS_TEST_TMPDIR/claim.sh" PR_TASK_ID_SH="$BATS_TEST_TMPDIR/taskid.sh"
  trusted_list "$BOT"
  protected bot/topic false
  jq -n --arg a "$BOT" --arg s "$SHA" '{isDraft:false,labels:[],title:"t",body:"b",author:{login:$a},headRefName:"bot/topic",headRefOid:$s,changedFiles:1,isCrossRepository:false,statusCheckRollup:[{conclusion:"SUCCESS"}]}' > "$RFX/pr.json"
  echo '[{"filename":"a.sh","status":"modified"}]' > "$RFX/files.json"
  merge 7 --match-head "$SHA"; [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  # the same, with the real review-state.sh: no clean review comment, no merge
  : > "$RGH_LOG"; unset REVIEW_STATE_SH
  merge 7 --match-head "$SHA"; not_merged
  export REVIEW_STATE_SH="$BATS_TEST_TMPDIR/review.sh"
  : > "$RGH_LOG"
  echo '[{"filename":"dev/address-pr-trusted-authors.txt","status":"modified"}]' > "$RFX/files.json"
  merge 7 --match-head "$SHA"; not_merged
}
