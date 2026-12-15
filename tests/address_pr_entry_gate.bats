#!/usr/bin/env bats
# address-pr/scripts/entry-gate.sh — the §1 / §1.3 / §1.6 entry decision.
# Offline: the shared fake gh, plus stubs for pr-owner, pr_task_id and auto-pick.

load test_helper
load address_pr_gh_repo
bats_require_minimum_version 1.5.0

GATE="$REPO_ROOT/address-pr/scripts/entry-gate.sh"

setup() {
  FX="$BATS_TEST_TMPDIR/fx"; mkdir -p "$FX"
  echo 'me' > "$FX/api_user_jq_login.txt"
  echo '{"author":{"login":"me"},"headRefName":"t20000101-000001-thing"}' > "$FX/pr_view_12_json_author_headRefName.json"
  fake_gh "$FX"
  printf '#!/usr/bin/env bash\nexec gh "$@"\n' > "$BATS_TEST_TMPDIR/gh-sh.sh"
  export GH_SH="$BATS_TEST_TMPDIR/gh-sh.sh"
  # stubs: STUB_OWNER is the pr-owner answer (a call is logged), STUB_TASK the pr_task_id answer
  cat > "$BATS_TEST_TMPDIR/claim.sh" <<'STUB'
#!/usr/bin/env bash
echo "pr-owner $2" >> "$STUB_LOG"
echo "nocommits=${SESSION_PR_TASK_ID_NO_COMMITS:-0}" >> "$STUB_LOG.env"
printf '%s' "${STUB_OWNER-}"
exit "${STUB_OWNER_RC:-0}"
STUB
  printf '#!/usr/bin/env bash\nprintf "%%s" "${STUB_TASK-}"\n' > "$BATS_TEST_TMPDIR/taskid.sh"
  cat > "$BATS_TEST_TMPDIR/pick.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s' "${STUB_PICK-}"
STUB
  export TASK_CLAIM_SH="$BATS_TEST_TMPDIR/claim.sh" PR_TASK_ID_SH="$BATS_TEST_TMPDIR/taskid.sh" AUTO_PICK_SH="$BATS_TEST_TMPDIR/pick.sh"
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log"; : > "$STUB_LOG"
  export STUB_TASK=T20000101-000001
  # the claim takeover check: STUB_TAKEOVER=1 says it applies (a call is logged)
  # (STUB_FORCED=1 says the forced form, `--forced` as the fifth argument, applies)
  printf '#!/usr/bin/env bash\necho "takeover $*" >> "$STUB_LOG"\ncase " $* " in *" --forced "*) [ "${STUB_FORCED:-0}" = 1 ] ;; *) [ "${STUB_TAKEOVER:-0}" = 1 ] ;; esac\n' > "$BATS_TEST_TMPDIR/takeover.sh"
  export CLAIM_TAKEOVER_SH="$BATS_TEST_TMPDIR/takeover.sh"
}

# gate <arg> -> $status, $output (stdout only)
gate() { run --separate-stderr bash "$GATE" "$@"; }
field() { printf '%s' "$output" | jq -r ".$1"; }

@test "ours and claimed by this clone: proceed (0) with the full JSON" {
  STUB_OWNER=mine gate 12
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -c .)" = '{"number":12,"task_id":"T20000101-000001","author":"me","verdict":"mine","head_ref":"t20000101-000001-thing","head_sha":"","admitted":"gh-user"}' ]
}

@test "untracked (no task) proceeds with an empty task_id" {
  STUB_OWNER=untracked STUB_TASK= gate 12
  [ "$status" -eq 0 ]; [ "$(field verdict)" = untracked ]; [ "$(field task_id)" = "" ]
}

@test "free -> 10 and new -> 11 (claim first); the verdict says which" {
  STUB_OWNER=free gate 12; [ "$status" -eq 10 ]; [ "$(field verdict)" = free ]
  STUB_OWNER=new gate 12;  [ "$status" -eq 11 ]; [ "$(field verdict)" = new ]
}

@test "owned by another session defers (21) and keeps the owner in the verdict" {
  STUB_OWNER='owned:cc1-host:abcd' gate 12
  [ "$status" -eq 21 ]; [ "$(field verdict)" = 'owned:cc1-host:abcd' ]
}

@test "unknown, empty, garbage or failing pr-owner never proceeds (22)" {
  local o
  for o in unknown "" "mine-ish" "owned:" "MINE" "free extra"; do
    STUB_OWNER="$o" gate 12
    [ "$status" -eq 22 ] || { echo "owner '$o' -> $status"; return 1; }
    [ "$(field verdict)" = unknown ]
  done
  STUB_OWNER=mine STUB_OWNER_RC=1 gate 12; [ "$status" -eq 22 ]   # a failing pr-owner call is unknown even if it printed a verdict
}

@test "a foreign author is 20, and pr-owner is never consulted" {
  echo '{"author":{"login":"alice"},"headRefName":"x"}' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_OWNER=mine gate 12
  [ "$status" -eq 20 ]; [ "$(field verdict)" = foreign ]; [ "$(field author)" = alice ]
  [ ! -s "$STUB_LOG" ]
}

@test "an empty or missing author is foreign (fail closed)" {
  echo '{"author":{"login":""},"headRefName":"x"}' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  echo '{"author":null}' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  echo 'not json' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  [ ! -s "$STUB_LOG" ]
}

@test "an unreadable gh login or a failing gh pr view is foreign (20)" {
  FAKE_GH_FAIL='^api user' STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  echo '' > "$FX/api_user_jq_login.txt"
  STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  echo 'me' > "$FX/api_user_jq_login.txt"
  FAKE_GH_FAIL='^pr view' STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  [ ! -s "$STUB_LOG" ]
}

@test "a PR URL is reduced to its number; query, fragment and trailing slash are tolerated" {
  echo 'acme/repo' > "$FX/repo_view_json_nameWithOwner_jq_nameWithOwner.txt"
  STUB_OWNER=mine gate https://github.com/acme/repo/pull/12; [ "$status" -eq 0 ]; [ "$(field number)" = 12 ]
  STUB_OWNER=mine gate 'https://github.com/acme/repo/pull/12/files?x=1#y'; [ "$status" -eq 0 ]; [ "$(field number)" = 12 ]
  grep -q '^pr-owner 12$' "$STUB_LOG"
}

@test "a PR URL for another repo, or when this repo is unreadable, is refused (2) before any gate" {
  echo 'acme/repo' > "$FX/repo_view_json_nameWithOwner_jq_nameWithOwner.txt"
  STUB_OWNER=mine gate https://github.com/acme/other/pull/12
  [ "$status" -eq 2 ]; [ -z "$output" ]; [[ "$stderr" == *"acme/other"*"acme/repo"* ]]
  FAKE_GH_FAIL='^repo view' STUB_OWNER=mine gate https://github.com/acme/repo/pull/12; [ "$status" -eq 2 ]
  STUB_OWNER=mine gate https://github.com/ACME/Repo/pull/12; [ "$status" -eq 0 ]   # case-insensitive
  [ ! -s "$STUB_LOG" ] || [ "$(wc -l < "$STUB_LOG" | tr -d ' ')" = 1 ]
}

@test "- auto-picks: the picked number is gated, nothing picked is exit 1" {
  STUB_PICK='{"number":12,"title":"t","createdAt":"x","reason":"mine"}' STUB_OWNER=mine gate -
  [ "$status" -eq 0 ]; [ "$(field number)" = 12 ]
  STUB_PICK= gate -
  [ "$status" -eq 1 ]; [ -z "$output" ]
  STUB_PICK='garbage' gate -; [ "$status" -eq 1 ]
}

@test "usage errors exit 2" {
  gate; [ "$status" -eq 2 ]
  gate 12 13; [ "$status" -eq 2 ]
  gate abc; [ "$status" -eq 2 ]
  gate '12;ls'; [ "$status" -eq 2 ]
  gate https://github.com/acme/repo/issues/12; [ "$status" -eq 2 ]
}

@test "the gate is read-only: no write-shaped gh call" {
  STUB_OWNER=free gate 12
  refute_calls "$FAKE_GH_LOG" '^(pr (merge|comment|edit|review)|workflow run|api .*(-X|--method|-f))'
}

# --- --force-claim (T20261215-137322) ----------------------------------------

HOLDER=cc1-aaaaaaaa:bbbbbbbbbbbbbbbb

@test "force-claim alone on an owned PR: exit 23, the holder and the flag to type on stderr, nothing admitted" {
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim
  [ "$status" -eq 23 ]
  [ "$(field verdict)" = "owned:$HOLDER" ]; [ "$(field admitted)" = gh-user ]
  [[ "$stderr" == *"$HOLDER"* ]]; [[ "$stderr" == *"--force-claim=$HOLDER"* ]]
  refute_calls "$STUB_LOG" '^takeover .*--forced'
}

@test "force-claim with a wrong value is 23 again; the right value is 13" {
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim=cc1-aaaaaaaa:cccccccccccccccc
  [ "$status" -eq 23 ]
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim=cc1-aaaaaaaa
  [ "$status" -eq 23 ]
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim="$HOLDER"
  [ "$status" -eq 13 ]; [ "$(field verdict)" = "owned:$HOLDER" ]; [ "$(field task_id)" = T20000101-000001 ]
}

@test "the typed holder is compared without whitespace, and either argument order works" {
  STUB_OWNER="owned:$HOLDER" gate "--force-claim=cc1-aaaaaaaa: bbbbbbbbbbbbbbbb" 12
  [ "$status" -eq 13 ]
  STUB_OWNER="owned:Alex" gate 12 "--force-claim=Alex"
  [ "$status" -eq 13 ]
}

@test "force-claim on a claim-only takeover PR of the holder: 12, admitted as forced" {
  STUB_OWNER="owned:$HOLDER" STUB_FORCED=1 gate 12 --force-claim="$HOLDER"
  [ "$status" -eq 12 ]; [ "$(field verdict)" = reclaim ]; [ "$(field admitted)" = claim-takeover:forced ]
  grep -q "^takeover 12 T20000101-000001 $HOLDER .* --forced" "$STUB_LOG"
}

@test "force-claim never reaches the forced check without the typed holder" {
  STUB_OWNER="owned:$HOLDER" STUB_FORCED=1 gate 12 --force-claim
  [ "$status" -eq 23 ]
  refute_calls "$STUB_LOG" '--forced'
}

@test "force-claim is refused (2) with auto-pick, in cron mode, twice, or with an unknown flag" {
  STUB_PICK='{"number":12}' STUB_OWNER="owned:$HOLDER" gate - --force-claim="$HOLDER"
  [ "$status" -eq 2 ]; [ -z "$output" ]
  CCXP_CRON_MODE=1 STUB_OWNER="owned:$HOLDER" gate 12 --force-claim="$HOLDER"
  [ "$status" -eq 2 ]; [ -z "$output" ]; [[ "$stderr" == *"unattended"* ]]
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim --force-claim; [ "$status" -eq 2 ]
  STUB_OWNER="owned:$HOLDER" gate 12 --force; [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "force-claim changes no other verdict" {
  STUB_OWNER=mine gate 12 --force-claim="$HOLDER"; [ "$status" -eq 0 ]
  STUB_OWNER=free gate 12 --force-claim="$HOLDER"; [ "$status" -eq 10 ]
  STUB_OWNER=new gate 12 --force-claim="$HOLDER"; [ "$status" -eq 11 ]
  STUB_OWNER=unknown gate 12 --force-claim="$HOLDER"; [ "$status" -eq 22 ]
  STUB_OWNER="owned:$HOLDER" STUB_TASK= gate 12 --force-claim="$HOLDER"; [ "$status" -eq 21 ]   # no task id: nothing to take over
  echo '{"author":{"login":"alice"},"headRefName":"x"}' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_OWNER="owned:$HOLDER" gate 12 --force-claim="$HOLDER"; [ "$status" -eq 20 ]
}

@test "without the flag an owned PR is still 21 and the forced check is never asked" {
  STUB_OWNER="owned:$HOLDER" STUB_FORCED=1 gate 12
  [ "$status" -eq 21 ]
  refute_calls "$STUB_LOG" '--forced'
}

@test "address-pr SKILL.md runs entry-gate and the exit-code list covers every code" {
  grep -q 'address-pr/scripts/entry-gate.sh' "$REPO_ROOT/address-pr/SKILL.md"
  local c
  for c in 10 11 12 13 20 21 22 23; do grep -qE "^- \`$c\` " "$REPO_ROOT/address-pr/SKILL.md" || { echo "no entry for exit $c"; return 1; }; done
}

# --- trusted authors (T20261214-375954) -------------------------------------

BOT=app/synx-build-pipeline-bot
LIST=dev/address-pr-trusted-authors.txt

# repo_gh <author> — the repo stub with PR 12 by <author> (changes a.sh only)
repo_gh() {
  fake_repo_gh
  jq -n --arg a "$1" '{author:{login:$a},headRefName:"release/1.0",headRefOid:"abc123",changedFiles:1}' > "$RFX/pr.json"
  echo '[{"filename":"a.sh","status":"modified"}]' > "$RFX/files.json"
}

@test "a listed bot is admitted and the JSON names the rule" {
  repo_gh "$BOT"; trusted_list "$BOT"
  STUB_OWNER=untracked STUB_TASK= gate 12
  [ "$status" -eq 0 ]; [ "$(field verdict)" = untracked ]; [ "$(field author)" = "$BOT" ]
  [ "$(field admitted)" = "trusted-author:$LIST" ]; [ "$(field head_sha)" = abc123 ]
}

@test "an unlisted bot is refused (20): no write call, no ownership lookup" {
  repo_gh app/other-bot; trusted_list "$BOT"
  STUB_OWNER=mine gate 12
  [ "$status" -eq 20 ]; [ "$(field verdict)" = foreign ]; [ "$(field admitted)" = "" ]
  [ ! -s "$STUB_LOG" ]
  refute_calls "$RGH_LOG" '^(pr (merge|comment|edit|review)|workflow run|api .*(-X|--method|-f))'
}

@test "a list that exists only on the PR head admits nobody" {
  repo_gh "$BOT"
  mkdir -p "$RFX/contents/abc123/dev"; echo "$BOT" > "$RFX/contents/abc123/$LIST"
  STUB_OWNER=mine gate 12
  [ "$status" -eq 20 ]
  refute_calls "$RGH_LOG" 'ref=(abc123|release)'
}

@test "a missing or malformed list is today's behaviour: bot foreign, gh user unchanged" {
  repo_gh "$BOT"
  STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  trusted_list "$BOT" 'app/*'; STUB_OWNER=mine gate 12; [ "$status" -eq 20 ]
  [[ "$stderr" == *"line 2"* ]]
  repo_gh me
  STUB_OWNER=mine gate 12; [ "$status" -eq 0 ]; [ "$(field admitted)" = gh-user ]
  trusted_list 'app/*'; STUB_OWNER=mine gate 12; [ "$status" -eq 0 ]; [ "$(field admitted)" = gh-user ]
  refute_calls "$RGH_LOG" 'contents'
}

@test "a trusted author's PR that changes the list is not admitted" {
  repo_gh "$BOT"; trusted_list "$BOT"
  echo "[{\"filename\":\"$LIST\",\"status\":\"modified\"}]" > "$RFX/files.json"
  STUB_OWNER=mine gate 12
  [ "$status" -eq 20 ]; [ "$(field verdict)" = foreign ]; [ ! -s "$STUB_LOG" ]
}

@test "a trusted author on a task another claimant holds still defers (21); no takeover check" {
  repo_gh "$BOT"; trusted_list "$BOT"
  STUB_TAKEOVER=1 STUB_OWNER='owned:cc1-host:abcd' gate 12
  [ "$status" -eq 21 ]; refute_calls "$STUB_LOG" '^takeover'
}

@test "commit headlines are ignored for an app author only" {
  repo_gh "$BOT"; trusted_list "$BOT" alice
  STUB_OWNER=untracked gate 12; [ "$(tail -1 "$STUB_LOG.env")" = nocommits=1 ]
  repo_gh alice; trusted_list "$BOT" alice
  SESSION_PR_TASK_ID_NO_COMMITS=1 STUB_OWNER=untracked gate 12; [ "$(tail -1 "$STUB_LOG.env")" = nocommits=0 ]
  repo_gh me
  SESSION_PR_TASK_ID_NO_COMMITS=1 STUB_OWNER=mine gate 12; [ "$(tail -1 "$STUB_LOG.env")" = nocommits=0 ]
}

@test "with the real task id and ownership scripts, a bot's old commit headline claims nothing" {
  local root; root="$(space_skills_root)"
  unset TASK_CLAIM_SH PR_TASK_ID_SH SPACE_PR_TASK_ID
  cp "$REPO_ROOT/_session/pr_task_id.sh" "$root/_session/pr_task_id.sh"
  isolate_claimant_state
  repo_gh "$BOT"; trusted_list "$BOT"
  jq '. + {body:"merge back",commits:[{messageHeadline:"fix: thing (T20000101-000001)"}]}' "$RFX/pr.json" > "$RFX/pr.tmp" && mv "$RFX/pr.tmp" "$RFX/pr.json"
  run --separate-stderr bash "$root/address-pr/scripts/entry-gate.sh" 12
  [ "$status" -eq 0 ] || { echo "$status $output $stderr"; return 1; }
  [ "$(field verdict)" = untracked ]; [ "$(field task_id)" = "" ]
}

# --- claim takeover (T20261214-375954) --------------------------------------

@test "owned + a claim takeover PR of ours: verdict reclaim, exit 12" {
  echo '{"author":{"login":"me"},"headRefName":"t20000101-000001-thing","headRefOid":"abc123"}' > "$FX/pr_view_12_json_author_headRefName.json"
  STUB_TAKEOVER=1 STUB_OWNER='owned:cc1-host:abcd' gate 12
  [ "$status" -eq 12 ]; [ "$(field verdict)" = reclaim ]; [ "$(field admitted)" = claim-takeover ]
  assert_calls "$STUB_LOG" '^takeover 12 T20000101-000001 cc1-host:abcd abc123$'
}

@test "every other owned: case still defers (21)" {
  STUB_OWNER='owned:cc1-host:abcd' gate 12
  [ "$status" -eq 21 ]; [ "$(field verdict)" = 'owned:cc1-host:abcd' ]
  STUB_TAKEOVER=1 STUB_TASK= STUB_OWNER='owned:cc1-host:abcd' gate 12; [ "$status" -eq 21 ]
}

@test "the takeover check runs only on an owned: verdict" {
  local o
  for o in mine untracked free new unknown; do STUB_TAKEOVER=1 STUB_OWNER="$o" gate 12; done
  refute_calls "$STUB_LOG" '^takeover'
}

@test "address-pr SKILL.md states the reclaim exit, the admitting rule and the no-write rule" {
  local skill="$REPO_ROOT/address-pr/SKILL.md"
  grep -qE '^- `12` ' "$skill"
  grep -q 'admitted by:' "$skill"
  grep -q 'never push, force-push or commit to the PR head' "$skill"
  grep -q 'does not auto-pick trusted authors' "$skill"
  grep -q 'merge.sh <number> --match-head' "$skill"
  grep -q 'review-state.sh <NUMBER> --verdict' "$skill"
  grep -q 'skip this step for `admitted: claim-takeover`' "$skill"
}
