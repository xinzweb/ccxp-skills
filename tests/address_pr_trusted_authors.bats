#!/usr/bin/env bats
# address-pr/scripts/trusted-authors.sh — the per-repo trusted author list, read
# from the default branch only. Offline: tests/address_pr_gh_repo.bash.

load test_helper
load address_pr_gh_repo
bats_require_minimum_version 1.5.0

TA="$REPO_ROOT/address-pr/scripts/trusted-authors.sh"
LIST=dev/address-pr-trusted-authors.txt
BOT=app/synx-build-pipeline-bot

setup() { fake_repo_gh; }

ta() { run --separate-stderr bash "$TA" "$@"; }

@test "check: a listed login is trusted and the list's path is printed" {
  trusted_list "$BOT"
  ta check "$BOT"
  [ "$status" -eq 0 ]; [ "$output" = "$LIST" ]
}

@test "check: the list is read from the default branch, raw, and from nowhere else" {
  mkdir -p "$RFX/contents/deadbeef/dev"; echo "$BOT" > "$RFX/contents/deadbeef/$LIST"
  ta check "$BOT"
  [ "$status" -eq 1 ]; [ -z "$output" ]
  assert_calls "$RGH_LOG" "^api -H Accept: application/vnd.github.raw\\+json repos/acme/repo/contents/$LIST\\?ref=main\$"
  refute_calls "$RGH_LOG" 'ref=deadbeef'
  [ ! -e "$BATS_TEST_TMPDIR/$LIST" ]
}

@test "check: a list in the working tree is ignored" {
  mkdir -p "$BATS_TEST_TMPDIR/wt/dev"; echo "$BOT" > "$BATS_TEST_TMPDIR/wt/$LIST"
  cd "$BATS_TEST_TMPDIR/wt"
  ta check "$BOT"
  [ "$status" -eq 1 ]
}

@test "check: matching ignores case on both sides" {
  trusted_list 'App/Synx-Build-Pipeline-BOT' 'Some_User'
  ta check "$BOT"; [ "$status" -eq 0 ]
  ta check some_user; [ "$status" -eq 0 ]
}

@test "check: exact matches only, no prefix, suffix or glob" {
  trusted_list "$BOT"
  local login
  for login in 'app/*' 'app/synx' "$BOT-evil" "x$BOT" 'synx-build-pipeline-bot' "$BOT[bot]" '*' '' "$BOT
alice"; do
    ta check "$login"
    [ "$status" -eq 1 ] || { echo "'$login' was trusted"; return 1; }
  done
}

@test "check: comments and blank lines are skipped; a comment never trusts" {
  trusted_list '# bots' '' '   ' '  # app/commented' "$BOT"
  ta check "$BOT"; [ "$status" -eq 0 ]
  ta check app/commented; [ "$status" -eq 1 ]
}

@test "check: a last line without a newline still counts" {
  mkdir -p "$RFX/contents/main/dev"; printf '%s' "$BOT" > "$RFX/contents/main/$LIST"
  ta check "$BOT"; [ "$status" -eq 0 ]
}

@test "check: one malformed line rejects the whole list and names the line" {
  local bad
  for bad in 'app/*' 'app/synx*' 'two words' "$BOT # inline" 'x[bot]' 'team/name' 'app/a/b' '-dash' ' lead' 'trail ' 'a?b'; do
    trusted_list "$BOT" '# c' "$bad"
    ta check "$BOT"
    [ "$status" -eq 1 ] || { echo "list with '$bad' was accepted"; return 1; }
    [[ "$stderr" == *"line 3"* ]] || { echo "no line number for '$bad': $stderr"; return 1; }
  done
}

@test "check: missing list, API failure, unreadable default branch and a directory answer all mean not trusted" {
  ta check "$BOT"; [ "$status" -eq 1 ]                       # 404
  trusted_list "$BOT"
  RGH_FAIL='^repo view' ta check "$BOT"; [ "$status" -eq 1 ]
  RGH_FAIL='contents' ta check "$BOT"; [ "$status" -eq 1 ]
  echo '{"nameWithOwner":"acme/repo","defaultBranchRef":{"name":""}}' > "$RFX/repo.json"
  ta check "$BOT"; [ "$status" -eq 1 ]
  echo '{"nameWithOwner":"acme/repo"}' > "$RFX/repo.json"
  ta check "$BOT"; [ "$status" -eq 1 ]
  echo '{"nameWithOwner":"acme/repo","defaultBranchRef":{"name":"main"}}' > "$RFX/repo.json"
  rm "$RFX/contents/main/$LIST"; mkdir "$RFX/contents/main/$LIST"; touch "$RFX/contents/main/$LIST/x"
  ta check "$BOT"; [ "$status" -eq 1 ]
}

@test "check: a base64 JSON answer (no raw media type) is not a list" {
  mkdir -p "$RFX/contents/main/dev"
  printf '{"encoding":"base64","content":"%s"}\n' "$(printf '%s\n' "$BOT" | base64)" > "$RFX/contents/main/$LIST"
  ta check "$BOT"; [ "$status" -eq 1 ]
}

files() { printf '%s' "$1" > "$RFX/files.json"; }

@test "untouched: passes when the PR leaves the list alone" {
  files '[{"filename":"a.sh","status":"modified"},{"filename":"dev/other.txt","status":"added"}]'
  ta untouched 12 2
  [ "$status" -eq 0 ]
  assert_calls "$RGH_LOG" 'repos/acme/repo/pulls/12/files'
}

@test "untouched: a PR that edits, removes or renames away the list is refused" {
  files "[{\"filename\":\"$LIST\",\"status\":\"modified\"}]"; ta untouched 12 1; [ "$status" -eq 1 ]
  [[ "$stderr" == *"$LIST"* ]]
  files "[{\"filename\":\"$LIST\",\"status\":\"removed\"}]"; ta untouched 12 1; [ "$status" -eq 1 ]
  files "[{\"filename\":\"elsewhere.txt\",\"previous_filename\":\"$LIST\",\"status\":\"renamed\"}]"; ta untouched 12 1; [ "$status" -eq 1 ]
}

@test "untouched: a file list that is short, unreadable or not a list is refused" {
  files '[{"filename":"a.sh"}]'; ta untouched 12 2; [ "$status" -eq 1 ]
  RGH_FAIL='pulls/12/files' ta untouched 12 1; [ "$status" -eq 1 ]
  files '{"message":"Not Found"}'; ta untouched 12 1; [ "$status" -eq 1 ]
  files 'garbage'; ta untouched 12 1; [ "$status" -eq 1 ]
  files '[]'; ta untouched 12 ''; [ "$status" -eq 1 ]
}

@test "usage errors are never a yes" {
  trusted_list "$BOT"
  ta; [ "$status" -ne 0 ]
  ta check; [ "$status" -ne 0 ]
  ta bogus "$BOT"; [ "$status" -ne 0 ]
  ta untouched abc 1; [ "$status" -ne 0 ]
}

@test "this repo ships a list with no entries" {
  [ -f "$REPO_ROOT/$LIST" ]
  run ! grep -Ev '^[[:space:]]*(#.*)?$' "$REPO_ROOT/$LIST"
}
