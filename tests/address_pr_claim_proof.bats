#!/usr/bin/env bats
# claim-takeover.sh --proof, and review-state.sh / merge.sh that act on it (T20270101-109628):
# a PR that only claims or releases one task merges without a review agent; anything else,
# or any doubt, gets the usual review. Offline: the repo gh stub of address_pr_gh_repo.bash.

load test_helper
load address_pr_gh_repo
bats_require_minimum_version 1.5.0

ID=T20000101-000001
NAME=$ID-thing.md
TASK="dev/TODO/$NAME"
OTHER_HOLDER=cc1-00000000:aaaaaaaaaaaaaaaa
SHA=1111111111111111111111111111111111111111
MB=5555555555555555555555555555555555555555

setup() {
  ROOT="$(space_skills_root)"
  fake_repo_gh
  isolate_claimant_state
  CLONE="$BATS_TEST_TMPDIR/clone"
  git init -q "$CLONE"
  cd "$CLONE" || return 1
  MINE="$(bash "$ROOT/_session/task_claim.sh" claimant-id)"
  mkdir -p "$RFX/contents/main/dev/TODO" "$RFX/contents/$MB/dev/TODO" "$RFX/contents/$SHA/dev/TODO" "$RFX/trees"
  jq -n --arg s "$SHA" '{author:{login:"me"},headRefOid:$s,baseRefName:"main",changedFiles:1,
    headRefName:"t20000101-000001-claim",isDraft:false,labels:[],title:"claim",body:"",
    isCrossRepository:false,statusCheckRollup:[{conclusion:"SUCCESS"}]}' > "$RFX/pr.json"
  files modified
  one_commit
  trees "$SHA" 100644
  trees "$MB" 100644
  claim
}

files() { echo "[{\"filename\":\"${2:-$TASK}\",\"status\":\"$1\"}]" > "$RFX/files.json"; }
one_commit() {
  jq -n --arg s "$SHA" --arg m "$MB" --arg f "$TASK" '{total_commits:1,commits:[{sha:$s,parents:[{sha:$m}]}],
    merge_base_commit:{sha:$m},files:[{filename:$f,status:"modified"}]}' > "$RFX/compare.json"
}
edit_json() { jq "$2" "$RFX/$1" > "$RFX/edit" && mv "$RFX/edit" "$RFX/$1"; }
# trees <commit> <mode> [type]: dev/ -> TODO/ -> the task file
trees() {
  local d="${1:0:39}d" t="${1:0:39}e"
  echo "{\"tree\":[{\"path\":\"dev\",\"type\":\"tree\",\"mode\":\"040000\",\"sha\":\"$d\"}]}" > "$RFX/trees/$1.json"
  echo "{\"tree\":[{\"path\":\"TODO\",\"type\":\"tree\",\"mode\":\"040000\",\"sha\":\"$t\"}]}" > "$RFX/trees/$d.json"
  echo "{\"tree\":[{\"path\":\"$NAME\",\"type\":\"${3:-blob}\",\"mode\":\"$2\",\"sha\":\"$t\"}]}" > "$RFX/trees/$t.json"
}

free_file() {
  cat <<EOF
---
status: Open
estimation: 1
description: a thing
claimed_by:
---

# $ID: a thing

status: this body line is not a claim field
claimed_by: neither is this one
EOF
}
held_file() {
  free_file | sed -e '1,6s/^status: Open$/status: In Progress/' \
    -e "1,6s/^claimed_by:\$/claimed_by: $MINE\\nclaimed_role: interactive\\nclaimed_session: 1a2b3c4d\\nscheduled: 2000-01-03/"
}
released_file() {
  held_file | sed -e '1,9s/^status: In Progress$/status: Open/' -e '1,9s/^claimed_by: .*/claimed_by:/' \
    -e '1,9s/^claimed_role: .*/claimed_role:/' -e '1,9s/^claimed_session: .*/claimed_session:/'
}
# put <main|parent|head> reads the file on stdin
put() {
  local ref; case "$1" in main) ref=main ;; parent) ref=$MB ;; head) ref=$SHA ;; esac
  cat > "$RFX/contents/$ref/$TASK"
}
claim() { free_file | put main; free_file | put parent; held_file | put head; }
release() { held_file | put main; held_file | put parent; released_file | put head; }
# head_claim <sed-expr> / head_release <sed-expr>: the PR head's copy, changed
head_claim() { claim; held_file | sed "$1" | put head; }
head_release() { release; released_file | sed "$1" | put head; }
# both <sed-expr>: the claim on a task file that has these lines too, on every side
both() { free_file | sed "$1" | put main; free_file | sed "$1" | put parent; held_file | sed "$1" | put head; }

proof() { run --separate-stderr bash "$ROOT/address-pr/scripts/claim-takeover.sh" 12 "" "" "${GATED:-$SHA}" --proof; }
proven() { proof; [ "$status" -eq 0 ] && [ "$output" = "$1 $ID" ] || { echo "refused ($status $output): $stderr"; return 1; }; }
refused() { proof; [ "$status" -eq 1 ] && [ -z "$output" ] || { echo "proven ($status $output) $stderr"; return 1; }; }

# --- what passes -------------------------------------------------------------

@test "a claim is proven, in the shapes claim-pr.sh writes, and the proof writes nothing" {
  proven claim
  head_claim '1,9s/^status: In Progress$/status: Design/'; proven claim
  head_claim '1,9{/^claimed_session:/d;}'; proven claim
  free_file | sed '1,6s/^status: Open$/status: Design/' | put main
  free_file | sed '1,6s/^status: Open$/status: Design/' | put parent
  held_file | put head; proven claim
  both '1,6s/^claimed_by:$/claimed_by: none/'; free_file | sed '1,6s/^claimed_by:$/claimed_by: none/' | put parent
  held_file | put head; proven claim
  refute_calls "$RGH_LOG" '^(pr (merge|comment|edit|review)|workflow run|api .*(-X|--method|-f))'
}

@test "a release is proven the same way: In Progress to Open, every other status kept" {
  release; proven release
  local s
  for s in Design Review "Review — PR open"; do
    held_file | sed "1,9s/^status: In Progress\$/status: $s/" | put main
    held_file | sed "1,9s/^status: In Progress\$/status: $s/" | put parent
    released_file | sed "1,9s/^status: Open\$/status: $s/" | put head
    proven release
  done
  head_release '1,9{/^claimed_session:/d;}'; proven release
}

# --- the diff ----------------------------------------------------------------

@test "a second file, a queue row change included, is not claim only" {
  edit_json pr.json '.changedFiles = 2'
  echo "[{\"filename\":\"$TASK\",\"status\":\"modified\"},{\"filename\":\"dev/TODO/queue.md\",\"status\":\"modified\"}]" > "$RFX/files.json"
  refused
  edit_json pr.json '.changedFiles = 1'; refused   # the list and the count disagree
}

@test "a rename, an added or a removed file, and a move to JOURNAL are refused" {
  local s
  for s in renamed added removed copied; do files "$s"; refused; done
  files renamed "dev/JOURNAL/2000-01-01-$NAME"; refused
}

@test "a file outside dev/TODO is refused" {
  local p
  for p in dev/TODO/queue.md "dev/PARKING/$NAME" "dev/JOURNAL/$NAME" "dev/TODO/sub/$NAME" "x/dev/TODO/$NAME" SKILL.md; do
    files modified "$p"; refused
  done
}

@test "a mode change, a symlink and a submodule are refused, before or after" {
  local side
  for side in "$SHA" "$MB"; do
    trees "$side" 100755; refused
    trees "$side" 120000; refused
    trees "$side" 160000 commit; refused
    trees "$side" 100644; proven claim
  done
  rm "$RFX/trees/$SHA.json"; refused
}

@test "a body line is refused, claiming and releasing" {
  head_claim 's/^# T.*/# renamed/'; refused
  head_claim 's/^claimed_by: neither.*/claimed_by: x/'; refused
  claim; { held_file; echo "one more line"; } | put head; refused
  claim; printf '%s' "$(held_file)" | put head; refused   # only the last newline
  head_release 's/^status: this body line.*/status: Done/'; refused
}

@test "another frontmatter field, changed, added or removed, is refused" {
  head_claim 's/^description: a thing$/description: another/'; refused
  head_claim 's/^estimation: 1$/estimation: 1\ndepends_on: [x]/'; refused
  head_claim '1,9{/^estimation:/d;}'; refused
  head_claim 's/^estimation: 1$/"claimed_by": Mallory\nestimation: 1/'; refused
  head_claim 's/^estimation: 1$/claimed_by : Mallory\nestimation: 1/'; refused
  head_release 's/^description: a thing$/description: another/'; refused
}

@test "a value that is no plain claim value is refused" {
  local v long
  long="$(printf 'a%.0s' $(seq 1 5000))"
  for v in "$MINE # also this" "\"$MINE\"" "\&a $MINE" "!!str $MINE" "$MINE " "$MINE$long" "[$MINE]" "|" ">-"; do
    head_claim "1,9s/^claimed_by: .*/claimed_by: $v/"; refused
  done
  head_claim "1,9s/^claimed_by: .*/claimed_by: $MINE\\n  and more/"; refused
  head_claim "1,9s/^claimed_by: .*/claimed_by: $MINE\\n\\n  after a blank line/"; refused
  head_claim "1,9s/^claimed_by: .*/claimed_by: $MINE\\r/"; refused
  head_claim "1,9s/^claimed_role: .*/claimed_role: ccxp $long/"; refused
  head_claim '1,9s/^claimed_role: .*/claimed_role: owner/'; refused
  head_claim '1,9s/^claimed_session: .*/claimed_session: nothex12/'; refused
  head_claim '1,9s/^scheduled: .*/scheduled: 2000-01-03 and later/'; refused
  head_claim '1,9s/^status: In Progress$/status: In Progress — claimed today/'; refused
  head_claim "1,9s/^claimed_by: .*/claimed_by: $MINE\\nclaimed_by: Mallory/"; refused
  head_claim '1,9s/^scheduled: .*/scheduled: 2000-01-03\n- a list item/'; refused
}

@test "a claim field that takes over a value hanging under the old line is refused" {
  free_file | sed '1,6s/^status: Open$/status: Open\n  (waits)/' | put main
  free_file | sed '1,6s/^status: Open$/status: Open\n  (waits)/' | put parent
  held_file | put head; refused
}

@test "a claim line put inside another field's block is refused" {
  both 's/^description: a thing$/description: |\n  one\n  two/'; proven claim
  both 's/^description: a thing$/depends_on:\n- x/'
  free_file | sed 's/^description: a thing$/depends_on:\n- x/' | put parent
  held_file | sed 's/^description: a thing$/depends_on:\n- x/' | sed '1,12{/^claimed_role:/d;}' \
    | sed 's/^depends_on:$/depends_on:\nclaimed_role: ccxp/' | put head
  refused
}

@test "a claim line that moves is refused, the takeover record too" {
  local list='s/^description: a thing$/depends_on:\n- a\n- b/' record='s/^estimation: 1$/claimed_takeover_from:\nestimation: 1/'
  both "$list"; both "$list;$record"; proven claim
  held_file | sed "$list;$record" | sed '/^claimed_takeover_from:$/d' | sed 's/^- a$/- a\nclaimed_takeover_from:/' | put head
  refused
  held_file | sed "$list" | sed 's/^- b$/- b\nclaimed_takeover_from:/' | put head; refused
  claim; held_file | sed '1,12{/^claimed_by:/d;}' | sed "1,12s/^estimation: 1\$/claimed_by: $MINE\nestimation: 1/" | put head; refused
}

@test "a new claim line anywhere but above the closing fence is refused" {
  both 's/^description: a thing$/description: "a\nthing: here"/'; proven claim
  held_file | sed 's/^description: a thing$/description: "a\nthing: here"/' | sed '/^claimed_role:/d' \
    | sed 's/^description: "a$/description: "a\nclaimed_role: ccxp/' | put head
  refused
}

@test "the proven commit's own file list must agree with the PR's" {
  edit_json compare.json '.files += [{filename:"address-pr/scripts/merge.sh",status:"modified"}]'; refused
  one_commit; edit_json compare.json 'del(.files)'; refused
  one_commit; edit_json compare.json '.files[0].filename = "a.sh"'; refused
}

# --- status ------------------------------------------------------------------

@test "a status jump that only work may make is refused" {
  local s
  for s in Done Closed Parked Review Open; do head_claim "1,9s/^status: In Progress\$/status: $s/"; refused; done
  for s in Done Closed Parked Review Design; do head_release "1,9s/^status: Open\$/status: $s/"; refused; done
  head_claim '1,9{/^status:/d;}'; refused
  both '1,6s/^estimation: 1$/estimation: 1\nscheduled: 2000-01-03/'; held_file | put head
  free_file | sed '1,6s/^estimation: 1$/estimation: 1\nscheduled: 2000-01-03/' | put parent
  held_file | sed '1,9{/^scheduled:/d;}' | put head; refused   # a claim drops no date
}

@test "claiming a Done or a Review task is refused" {
  local s
  for s in Done Review; do
    both "1,6s/^status: Open\$/status: $s/"; held_file | sed "1,9s/^status: In Progress\$/status: $s/" | put head; refused
  done
}

@test "a release keeps scheduled and the takeover record" {
  head_release '1,9s/^scheduled: .*/scheduled: 2000-01-10/'; refused
  head_release '1,9{/^scheduled:/d;}'; refused
  held_file | sed "1,9s/^scheduled: .*/&\\nclaimed_takeover_from: $OTHER_HOLDER/" > "$RFX/held"
  put main < "$RFX/held"; put parent < "$RFX/held"
  released_file | sed '1,9s/^scheduled: .*/&\nclaimed_takeover_from:/' | put head; refused
}

# --- whose claim -------------------------------------------------------------

@test "somebody else's claim: neither taking it over nor clearing it is proven" {
  local h
  for h in "$OTHER_HOLDER" Alex "${MINE%%:*}:bbbbbbbbbbbbbbbb"; do
    # take over
    held_file | sed "1,9s/^claimed_by: .*/claimed_by: $h/" > "$RFX/theirs"
    put main < "$RFX/theirs"; put parent < "$RFX/theirs"; held_file | put head; refused
    held_file | sed "1,9s/^scheduled: .*/&\\nclaimed_takeover_from: $h/" | put head; refused
    # clear
    released_file | put head; refused
    # write a claim in their name on a free task
    claim; held_file | sed "1,9s/^claimed_by: .*/claimed_by: $h/" | put head; refused
  done
  claim; held_file | sed "1,9s/^scheduled: .*/&\\nclaimed_takeover_from: $OTHER_HOLDER/" | put head; refused
}

@test "the default branch's holder decides, whatever the PR was cut from" {
  held_file | sed "1,9s/^claimed_by: .*/claimed_by: $OTHER_HOLDER/" | put main; refused
  release; held_file | sed "1,9s/^claimed_by: .*/claimed_by: $OTHER_HOLDER/" | put main; refused
  release; free_file | put main; refused
}

# --- the commits, the head, the PR -------------------------------------------

@test "two commits, a merge commit or a base that is not the parent are refused" {
  edit_json compare.json '.total_commits = 2'; refused
  one_commit; edit_json compare.json '.commits[0].parents += [{sha:"6666666666666666666666666666666666666666"}]'; refused
  one_commit; edit_json compare.json '.commits[0].parents[0].sha = "6666666666666666666666666666666666666666"'; refused
  one_commit; edit_json compare.json '.commits[0].sha = "6666666666666666666666666666666666666666"'; refused
  one_commit; proven claim
}

@test "a moved head, another author, another base branch are refused" {
  GATED=2222222222222222222222222222222222222222 refused
  edit_json pr.json '.author.login = "alice"'; refused
  edit_json pr.json '.author.login = "me" | .baseRefName = "release/1.0"'; refused
  edit_json pr.json '.baseRefName = "main"'; proven claim
}

@test "every failed read refuses" {
  local f
  for f in '^repo view' '^api user' '^pr view' 'pulls/12/files' 'compare/main' 'git/trees/' \
    "contents/$TASK\\?ref=main" "contents/$TASK\\?ref=$SHA" "contents/$TASK\\?ref=$MB"; do
    RGH_FAIL="$f" refused
  done
}

# --- review-state.sh ---------------------------------------------------------

state() { run --separate-stderr bash "$ROOT/address-pr/scripts/review-state.sh" 12 "$@"; }
comment() { jq -n --arg b "$1" '[{user:{login:"me"},body:$b}]' > "$RFX/comments.json"; }

@test "review-state --verdict: proven only for a proven head with no open finding" {
  echo '[]' > "$RFX/comments.json"
  state --verdict; [ "$output" = "proven $SHA" ] || { echo "$status $output $stderr"; cat "$RGH_LOG"; return 1; }
  state;[ "$output" = "needs-review $SHA" ]
  CCXP_CLAIM_PROOF=0 state --verdict; [ "$output" = "needs-review $SHA" ]
  comment "**Claude Code review:** (sha: 2222222222222222222222222222222222222222) (clean)"
  state --verdict; [ "$output" = "proven $SHA" ]
  comment "**Claude Code review:** (sha: 2222222222222222222222222222222222222222)"
  state --verdict; [ "$output" = "needs-review $SHA" ]
  comment "**Claude Code review:** (sha: $SHA)"
  state --verdict; [ "$output" = "findings $SHA" ]
  echo '[]' > "$RFX/comments.json"
  head_claim 's/^# T.*/# renamed/'
  state --verdict; [ "$output" = "needs-review $SHA" ]
}

# --- merge.sh ----------------------------------------------------------------

merge_setup() {
  echo '[]' > "$RFX/comments.json"
  printf '{"protected":false}\n' > "$RFX/branches/t20000101-000001-claim.json"
  printf '#!/usr/bin/env bash\nexit "${GATE_RC:-0}"\n' > "$BATS_TEST_TMPDIR/gate.sh"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "{\\"head_sha\\":\\"%s\\",\\"admitted\\":\\"${ADMITTED:-claim-only}\\"}"\nexit "${EG_RC:-12}"\n' "$SHA" > "$BATS_TEST_TMPDIR/entry.sh"
  export PRE_MERGE_CHECK_SH="$BATS_TEST_TMPDIR/gate.sh" SUPPORT_GATE_SH="$BATS_TEST_TMPDIR/gate.sh" ENTRY_GATE_SH="$BATS_TEST_TMPDIR/entry.sh"
}
merge() { run --separate-stderr bash "$ROOT/address-pr/scripts/merge.sh" 12 "$@"; }
not_merged() { [ "$status" -ne 0 ] && refute_calls "$RGH_LOG" '^pr merge'; }

@test "merge.sh merges a proven claim with no review, pinned to the proven head" {
  merge_setup
  merge --match-head "$SHA"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  assert_calls "$RGH_LOG" "^pr merge 12 --rebase --delete-branch --match-head-commit $SHA\$"
}

@test "merge.sh keeps every other gate on a proven head" {
  merge_setup
  merge --match-head "$SHA" --auto; not_merged
  GATE_RC=1 merge --match-head "$SHA"; not_merged
  EG_RC=21 merge --match-head "$SHA"; not_merged
  merge; not_merged                                      # the claim-only admit still needs the pin
  edit_json pr.json '.labels = [{name:"hold"}]'; merge --match-head "$SHA"; not_merged
  edit_json pr.json '.labels = [] | .author.login = "alice"'; merge --match-head "$SHA"; not_merged
  CCXP_CLAIM_PROOF=0 merge --match-head "$SHA"; not_merged
}

@test "merge.sh wants the checks of a proven head finished and one successful" {
  merge_setup
  local r
  for r in '[]' '[{"conclusion":"","status":"IN_PROGRESS"}]' '[{"conclusion":"FAILURE"}]' \
    '[{"conclusion":"SUCCESS"},{"state":"PENDING"}]' '[{"conclusion":"SKIPPED"}]'; do
    edit_json pr.json ".statusCheckRollup = $r"; merge --match-head "$SHA"; not_merged
  done
  edit_json pr.json '.statusCheckRollup = [{"conclusion":"SUCCESS"},{"conclusion":"SKIPPED"}]'
  merge --match-head "$SHA"; [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
}

@test "merge.sh does not merge when the head moved after the proof" {
  merge_setup
  printf '#!/usr/bin/env bash\necho "proven 2222222222222222222222222222222222222222"\n' > "$BATS_TEST_TMPDIR/state.sh"
  REVIEW_STATE_SH="$BATS_TEST_TMPDIR/state.sh" merge --match-head "$SHA"; not_merged
}
