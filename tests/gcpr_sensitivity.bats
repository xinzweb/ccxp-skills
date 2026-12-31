#!/usr/bin/env bats
# Tests for `gcpr-prep.sh sensitivity-check` and its engine
# gcpr/scripts/sensitivity_check.py, plus the alias-before-writing step in the
# intake skills. Offline: fixture git repos under $BATS_TEST_TMPDIR. The names
# below are synthetic; the output must never contain them.

load test_helper
PREP="$REPO_ROOT/gcpr/scripts/gcpr-prep.sh"
TERM1="Zorblax"

setup() {
  R="$(make_fixture_repo "$BATS_TEST_TMPDIR/repo")"
  cd "$R"
  unset SENSITIVE_NAMES_DENYLIST SENSITIVE_NAMES_DENYLIST_FILE SENSITIVE_PII_EMAIL_ALLOW
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  DL="$BATS_TEST_TMPDIR/denylist"
  printf '# private list\n%s\nQuux Partners\n\n' "$TERM1" > "$DL"
}

_sens() { run bash "$PREP" sensitivity-check "$@"; }
_commit() { git add -A && git commit -q -m "$1"; }

@test "sensitivity-check: a message or text file that cannot be read is not clean (T20261230-204727)" {
  local flag
  for flag in --message-file --text-file; do
    SENSITIVE_NAMES_DENYLIST_FILE="$DL" _sens "$flag" "$BATS_TEST_TMPDIR/absent"
    [ "$status" -eq 2 ]
    [[ "$output" == *"SENSITIVITY=blocked reason="*"unreadable"* ]]
  done
}

@test "--text-only checks the given text alone, in any folder (T20261230-407320)" {
  local py="$REPO_ROOT/gcpr/scripts/sensitivity_check.py"
  echo "talk to $TERM1 tomorrow" >untracked.md
  echo "the build failed" >"$BATS_TEST_TMPDIR/msg"
  SENSITIVE_NAMES_DENYLIST_FILE="$DL" run python3 -B "$py" --text-only --text-file "$BATS_TEST_TMPDIR/msg"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  echo "$TERM1 build failed" >"$BATS_TEST_TMPDIR/msg"
  cd "$BATS_TEST_TMPDIR"
  SENSITIVE_NAMES_DENYLIST_FILE="$DL" run python3 -B "$py" --text-only --text-file "$BATS_TEST_TMPDIR/msg"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"msg:1"* && "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: an untracked file that cannot be read is not clean (T20261230-204727)" {
  [ "$(id -u)" != 0 ] || skip "root reads any file"
  echo "talk to $TERM1 tomorrow" >locked.md; chmod 000 locked.md
  SENSITIVE_NAMES_DENYLIST_FILE="$DL" _sens
  chmod 600 locked.md
  [ "$status" -eq 2 ]
  [[ "$output" == *"SENSITIVITY=blocked reason=untracked-file-unreadable"* ]]
}

@test "sensitivity-check: no deny-list configured -> warns, SKIPPED, exit 0" {
  echo "talk to $TERM1 tomorrow" > a.md
  _sens
  [ "$status" -eq 0 ]
  [[ "$output" == *"SENSITIVITY=skipped"* ]]
  [[ "$output" == *"WARNING no deny-list configured"* ]]
}

@test "sensitivity-check: a configured deny-list that cannot be read blocks, never skips (T20261231-333234)" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$BATS_TEST_TMPDIR/missing"
  _sens
  [ "$status" -eq 2 ]
  [[ "$output" == *"SENSITIVITY=blocked reason=deny-list-unreadable"* ]]
  # not even the inline list stands in for the file that was named
  SENSITIVE_NAMES_DENYLIST="$TERM1" _sens
  [ "$status" -eq 2 ]
}

@test "sensitivity-check: an unreadable default list file blocks; no default list at all does not" {
  _sens
  [ "$status" -eq 0 ]
  [ "$(id -u)" != 0 ] || skip "root reads any file"
  mkdir -p "$XDG_CONFIG_HOME/ccxp"
  echo "$TERM1" >"$XDG_CONFIG_HOME/ccxp/sensitive-aliases"
  chmod 000 "$XDG_CONFIG_HOME/ccxp/sensitive-aliases"
  _sens
  chmod 600 "$XDG_CONFIG_HOME/ccxp/sensitive-aliases"
  [ "$status" -eq 2 ]
}

@test "sensitivity-check: a staged name is found although the working file was changed after staging" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  echo "met $TERM1" > t.md; git add t.md
  echo "met nobody" > t.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT t.md:1"* && "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: --committed reads what a push publishes, a merge included, not the working tree" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  git checkout -q -b feature
  echo mine > mine.md; _commit mine
  git checkout -q main; echo "old $TERM1 note" > old.md; _commit old
  git checkout -q feature; git merge -q --no-edit main
  echo "draft about $TERM1" > uncommitted.md
  _sens --base main --committed
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  git checkout -q -b side; echo side > side.md; _commit side
  git checkout -q feature; git merge -q --no-ff -m "merge the $TERM1 work" side
  _sens --base main --committed
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"message:1"* && "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: file list hits added lines (tracked and untracked), prints file:line and count only" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'base\n' > t.md; _commit t
  printf 'base\nmet with %s today\n' "$TERM1" > t.md
  printf 'x\ny\nquux partners agreed\n' > new.txt
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT t.md:2"* ]]
  [[ "$output" == *"HIT new.txt:3"* ]]
  [[ "$output" == *"SENSITIVITY=blocked count=2"* ]]
  [[ "$output" != *"$TERM1"* ]]
  [[ "$output" != *"Quux"* ]]
  [[ "$output" != *"quux"* ]]
}

@test "sensitivity-check: inline list works when no file is set" {
  export SENSITIVE_NAMES_DENYLIST="$(printf 'Foo Corp\n%s\n' "$TERM1")"
  echo "see foo corp deal" > a.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT a.md:1"* ]]
}

@test "sensitivity-check: whole-word and case-insensitive" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf '%sx and x%s and %ss\n' "$TERM1" "$TERM1" "$TERM1" > a.md
  _sens
  [ "$status" -eq 0 ]
  [[ "$output" == *"SENSITIVITY=clean"* ]]
  printf '(zorblax), ZORBLAX.\n' > b.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT b.md:1"* ]]
}

@test "sensitivity-check: a name written inside CJK text is found (T20261230-407320)" {
  printf '张伟\n佐藤\n김민수\n%s\n' "$TERM1" > "$DL"
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf '昨天和张伟开了会\n佐藤さんに連絡\n김민수가 왔다\n向%s公司报价\n' "$TERM1" > a.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT a.md:1"* ]]
  [[ "$output" == *"HIT a.md:2"* ]]
  [[ "$output" == *"HIT a.md:3"* ]]
  [[ "$output" == *"HIT a.md:4"* ]]
  [[ "$output" != *"张伟"* ]]
  printf '我々%s\n%sㅋㅋ\n' "$TERM1" "$TERM1" > b.md
  _sens
  [[ "$output" == *"HIT b.md:1"* ]]
  [[ "$output" == *"HIT b.md:2"* ]]
}

@test "sensitivity-check: a Latin name stays whole-word next to accented letters and digits" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'é%s %sñ %s_x 9%s\n' "$TERM1" "$TERM1" "$TERM1" "$TERM1" > a.md
  _sens
  [ "$status" -eq 0 ]
}

@test "sensitivity-check: pre-existing and removed lines are not flagged" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'old %s\nkeep\n' "$TERM1" > a.md; _commit old
  printf 'keep\nnew line\n' > a.md
  _sens
  [ "$status" -eq 0 ]
  [[ "$output" == *"SENSITIVITY=clean"* ]]
}

@test "sensitivity-check: --base scans commits, add-then-remove and messages" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  git checkout -q -b feat
  printf 'one\n%s\n' "$TERM1" > a.md; _commit "add a"
  printf 'one\n' > a.md; _commit "drop the name from a"
  echo ok > b.md; _commit "notes from $TERM1 call"
  _sens --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT a.md:2 ("* ]]
  [[ "$output" == *"message:1"* ]]
  [[ "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: --message-file scans drafted text" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'title\n\nbody about %s\n' "$TERM1" > "$BATS_TEST_TMPDIR/msg"
  _sens --message-file "$BATS_TEST_TMPDIR/msg"
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT message-file:3"* ]]
  [[ "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: unknown base is a could-not-run (2), not clean" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  _sens --base nope
  [ "$status" -eq 2 ]
}

@test "pr/verbs/land.md runs sensitivity-check beside secrets-check" {
  grep -q 'gcpr-prep.sh sensitivity-check' "$REPO_ROOT/pr/verbs/land.md"
  grep -q 'SENSITIVE_NAMES_DENYLIST_FILE' "$REPO_ROOT/pr/verbs/land.md"
}

@test "intake skills tell the agent to alias names before writing" {
  for f in task/verbs/new.md task/verbs/track.md iterate/SKILL.md; do
    grep -q 'never paste raw email' "$REPO_ROOT/$f"
    grep -q 'customer A' "$REPO_ROOT/$f"
  done
}

@test "sensitivity-check: added lines starting with ++ are still scanned" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'a\n' > t.md; _commit t
  printf 'a\n++ %s\n+++ %s\n' "$TERM1" "$TERM1" > t.md
  git add t.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT t.md:2"* ]]
  [[ "$output" == *"HIT t.md:3"* ]]
}

@test "sensitivity-check: a matching filename is flagged and never printed" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  echo "clean content" > "notes-$TERM1.md"
  printf 'x\n%s\n' "$TERM1" > "plan-$TERM1.txt"
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *"file#"* ]]
  [[ "$output" != *"$TERM1"* ]]
  [[ "$output" != *"zorblax"* ]]
}

@test "sensitivity-check: a matching name in a committed path is flagged under --base" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  git checkout -q -b feat
  echo ok > "$TERM1.md"; _commit "add doc"
  _sens --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *":name"* ]]
  [[ "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: paths with spaces and quotes report the right file" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'a\n' > 'my file.txt'; printf 'a\n' > 'q"x.txt'; _commit t
  printf 'a\nb %s\n' "$TERM1" > 'my file.txt'; printf 'a\nb %s\n' "$TERM1" > 'q"x.txt'
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *'HIT my file.txt:2'* ]]
  [[ "$output" == *'HIT q"x.txt:2'* ]]
}

@test "sensitivity-check: 'term => alias' entry prints the alias, never the term" {
  printf 'Zorblax => customer A\n' > "$DL"
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  echo "met zorblax" > a.md
  _sens
  [ "$status" -eq 1 ]
  [[ "$output" == *'HIT a.md:1 use "customer A"'* ]]
  [[ "$output" != *[Zz]orblax* ]]
}

@test "sensitivity-check: default list file is read when no env is set" {
  mkdir -p "$XDG_CONFIG_HOME/ccxp"
  printf '%s\n' "$TERM1" > "$XDG_CONFIG_HOME/ccxp/sensitive-aliases"
  echo "met $TERM1" > a.md
  _sens
  [ "$status" -eq 1 ]
}

@test "sensitivity-check: --pii works without any list; allow-list env extends domains" {
  printf "write to %s\n" "jdoe@acme-corp"".io" > a.md
  _sens
  [ "$status" -eq 0 ]
  _sens --pii
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT a.md:1 [pii:email]"* ]]
  [[ "$output" != *acme-corp* ]]
  SENSITIVE_PII_EMAIL_ALLOW=acme-corp.io _sens --pii
  [ "$status" -eq 0 ]
}

@test "sensitivity-check: --text-file scans a whole file, redacting a matching path" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$DL"
  printf 'ok\nnote: %s\n' "$TERM1" > "$BATS_TEST_TMPDIR/ctx.md"
  printf 'x %s\n' "$TERM1" > "$BATS_TEST_TMPDIR/$TERM1.md"
  _sens --text-file "$BATS_TEST_TMPDIR/ctx.md" --text-file "$BATS_TEST_TMPDIR/$TERM1.md"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ctx.md:2"* ]]
  [[ "$output" == *"file#"* ]]
  [[ "$output" != *"$TERM1"* ]]
}

@test "sensitivity-check: --pii ignores package@version strings" {
  printf 'lodash@4.17.21 and actions/setup-node@v4.1.0 and git@gitlab.com:o/r.git\n' > a.md
  _sens --pii
  [ "$status" -eq 0 ]
}
