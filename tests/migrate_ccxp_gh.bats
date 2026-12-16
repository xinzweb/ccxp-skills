#!/usr/bin/env bats
# migrate/migrations/7.17.0-ccxp-gh-install.sh (T20261215-201828): the declinable install unit for the ccxp-gh binary.
# Fixtures only: HOME, the profile, the install location and the installer are all under $BATS_TEST_TMPDIR; the installer
# and the Go toolchain are stubs, so nothing is built, downloaded or installed and no real path is read or written.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR"
  unset CCXP_SESSION CCXP_MIGRATIONS_DIR CCXP_GH_STAMP_FILE
  export CCXP_LEDGER_FILE="$CLAUDE_CONFIG_DIR/ccxp-ledger.json" CCXP_REPOS_FILE="$CLAUDE_CONFIG_DIR/ccxp-repos.json" CCXP_SESSIONS_DIR="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR" "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/stubs"
  U="$REPO_ROOT/migrate/migrations/7.17.0-ccxp-gh-install.sh"
  M="$REPO_ROOT/migrate/scripts/migrate.sh"
  STAMP="$(tr -d '[:space:]' < "$REPO_ROOT/_gh/go/VERSION")"
  export CCXP_GH_BIN="$BATS_TEST_TMPDIR/bin/ccxp-gh"
  # stub installer: writes a fake binary that reports $FAKE_VERSION at --dest, records that it ran
  cat > "$BATS_TEST_TMPDIR/stubs/install.sh" <<'S'
#!/usr/bin/env bash
dest=""
while [ $# -gt 0 ]; do case "$1" in --dest) dest="$2"; shift 2 ;; *) shift ;; esac; done
echo "ran $dest" >> "$STUB_LOG"
[ "${STUB_FAIL:-}" = 1 ] && { echo "stub build failed" >&2; exit 1; }
mkdir -p "$(dirname "$dest")"
printf '#!/bin/sh\n[ "$1" = version ] && echo "ccxp-gh %s"\n' "${FAKE_VERSION:?}" > "$dest"
chmod 755 "$dest"
echo "installed $dest"
S
  printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/stubs/go"; chmod 755 "$BATS_TEST_TMPDIR/stubs/go"
  export CCXP_GH_INSTALLER="$BATS_TEST_TMPDIR/stubs/install.sh" CCXP_GH_GO="$BATS_TEST_TMPDIR/stubs/go"
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log" FAKE_VERSION="$STAMP"
}

# a fake already-installed binary that reports version $1
fake_binary() {
  printf '#!/bin/sh\n[ "$1" = version ] && echo "ccxp-gh %s"\n' "$1" > "$CCXP_GH_BIN"; chmod 755 "$CCXP_GH_BIN"
}

@test "title is one line" {
  run bash "$U" title; [ "$status" -eq 0 ]; [ "$(printf '%s\n' "$output" | wc -l)" -eq 1 ]; [ -n "$output" ]
}

@test "stamp: _gh/go/VERSION is the version the Go source reports" {
  src="$(sed -n 's/^const version = "\(.*\)"$/\1/p' "$REPO_ROOT/_gh/go/main.go")"
  [ -n "$src" ]; [ "$src" = "$STAMP" ]
}

@test "detect: due when the binary is missing" {
  run bash "$U" detect; [ "$status" -eq 0 ]
}

@test "detect: not due when the installed binary reports the repo stamp" {
  fake_binary "$STAMP"
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "detect: due when the reported version differs from the stamp" {
  fake_binary "not-$STAMP"
  run bash "$U" detect; [ "$status" -eq 0 ]
  printf '9\n' > "$BATS_TEST_TMPDIR/stamp"; export CCXP_GH_STAMP_FILE="$BATS_TEST_TMPDIR/stamp"
  fake_binary 9
  run bash "$U" detect; [ "$status" -eq 1 ]
  fake_binary 8
  run bash "$U" detect; [ "$status" -eq 0 ]
}

@test "detect: a binary that does not run, or reports no version, is due" {
  printf '#!/bin/sh\nexit 3\n' > "$CCXP_GH_BIN"; chmod 755 "$CCXP_GH_BIN"
  run bash "$U" detect; [ "$status" -eq 0 ]
}

@test "detect: an unreadable stamp is unknown, never due" {
  export CCXP_GH_STAMP_FILE="$BATS_TEST_TMPDIR/no-such-stamp"
  run bash "$U" detect; [ "$status" -eq 2 ]
}

@test "questions: install or skip while due and unanswered; none once answered" {
  run bash "$U" questions; [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | cut -f1)" = install ]
  [[ "$output" == *skip* ]]
  run bash "$U" answer install install; [ "$status" -eq 0 ]
  run bash "$U" questions; [ -z "$output" ]
}

@test "answer skip: detect is quiet, questions empty, apply does nothing, plain gh stays" {
  run bash "$U" answer install skip; [ "$status" -eq 0 ]
  run bash "$U" detect; [ "$status" -eq 1 ]
  run bash "$U" questions; [ -z "$output" ]
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ ! -e "$CCXP_GH_BIN" ]; [ ! -e "$STUB_LOG" ]
  run bash "$U" verify; [ "$status" -eq 0 ]
  run bash "$M" detect; [[ "$output" != *7.17.0-ccxp-gh-install* ]]
}

@test "answer: bad key or bad value is a usage error and records nothing" {
  run bash "$U" answer other skip; [ "$status" -eq 2 ]
  run bash "$U" answer install maybe; [ "$status" -eq 2 ]
  run bash "$U" detect; [ "$status" -eq 0 ]
  run bash "$U" questions; [ -n "$output" ]
}

@test "apply: exit 3 while the question is open; nothing is installed" {
  run bash "$U" apply; [ "$status" -eq 3 ]
  [ ! -e "$CCXP_GH_BIN" ]; [ ! -e "$STUB_LOG" ]
}

@test "apply: with install answered runs the installer on the chosen path; verify then passes and detect is quiet" {
  bash "$U" answer install install
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ "$(cat "$STUB_LOG")" = "ran $CCXP_GH_BIN" ]
  run bash "$U" verify; [ "$status" -eq 0 ]
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "apply: idempotent when already installed at the stamp" {
  fake_binary "$STAMP"; bash "$U" answer install install
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ ! -e "$STUB_LOG" ]
}

@test "apply: backs a stale binary up before the installer runs" {
  fake_binary old; bash "$U" answer install install
  run bash "$U" apply; [ "$status" -eq 0 ]
  ls "$BATS_TEST_TMPDIR/bin" | grep -q '^ccxp-gh\.before-install'
  grep -q 'ccxp-gh old' "$BATS_TEST_TMPDIR"/bin/ccxp-gh.before-install*
  run bash "$U" verify; [ "$status" -eq 0 ]
}

@test "apply: a failing installer exits 1, keeps the old binary and the install answer" {
  fake_binary old; bash "$U" answer install install
  STUB_FAIL=1 run bash "$U" apply; [ "$status" -eq 1 ]
  grep -q 'ccxp-gh old' "$CCXP_GH_BIN"
  run bash "$U" questions; [ -z "$output" ]
}

@test "apply: without a Go toolchain fails clearly, installs nothing and reopens the question for a later skip" {
  export CCXP_GH_GO="$BATS_TEST_TMPDIR/stubs/no-such-go"
  bash "$U" answer install install
  run --separate-stderr bash "$U" apply; [ "$status" -eq 1 ]
  [[ "$stderr" == *Go* && "$stderr" == *skip* ]]
  [ ! -e "$CCXP_GH_BIN" ]; [ ! -e "$STUB_LOG" ]
  run bash "$U" questions; [ "$(printf '%s\n' "$output" | cut -f1)" = install ]
  run bash "$U" apply; [ "$status" -eq 3 ]
  bash "$U" answer install skip
  run bash "$U" detect; [ "$status" -eq 1 ]
  run bash "$U" apply; [ "$status" -eq 0 ]
}

@test "apply: a dangling link at the install path is backed up as a link and replaced" {
  ln -s "$BATS_TEST_TMPDIR/gone" "$CCXP_GH_BIN"; bash "$U" answer install install
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ -L "$BATS_TEST_TMPDIR/bin/ccxp-gh.before-install" ]
  run bash "$U" verify; [ "$status" -eq 0 ]
}

@test "dry-run: reports a decline and an up-to-date install without planning an install" {
  bash "$U" answer install skip
  run bash "$U" dry-run; [[ "$output" == *declined* && "$output" != *"would run"* ]]
  rm -f "$CLAUDE_CONFIG_DIR/ccxp-gh-install.answer"; fake_binary "$STAMP"
  run bash "$U" dry-run; [[ "$output" == *"up to date"* && "$output" != *"would run"* ]]
}

@test "rollback: points at the backup of an earlier binary" {
  fake_binary old; bash "$U" answer install install; bash "$U" apply
  run bash "$U" rollback; [[ "$output" == *before-install* ]]
}

@test "answer through migrate.sh records the decline" {
  run bash "$M" answer 7.17.0-ccxp-gh-install install skip; [ "$status" -eq 0 ]
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "verify: fails while the binary is missing or stale and the owner has not declined" {
  run bash "$U" verify; [ "$status" -eq 1 ]
  fake_binary old
  run bash "$U" verify; [ "$status" -eq 1 ]
}

@test "dry-run: says what apply would do and writes nothing" {
  fake_binary old
  run bash "$U" dry-run; [ "$status" -eq 0 ]
  [[ "$output" == *"$CCXP_GH_BIN"* ]]
  [ ! -e "$STUB_LOG" ]
  [ -z "$(ls -A "$CCXP_PROFILE_DIR")" ]
  grep -q 'ccxp-gh old' "$CCXP_GH_BIN"; [ "$(ls "$BATS_TEST_TMPDIR/bin")" = ccxp-gh ]
}

@test "rollback: sets the installed binary aside, deletes nothing, detect is due again" {
  bash "$U" answer install install; bash "$U" apply
  run bash "$U" rollback; [ "$status" -eq 0 ]
  [ ! -e "$CCXP_GH_BIN" ]
  ls "$BATS_TEST_TMPDIR/bin" | grep -q '^ccxp-gh\.rolled-back-'
  grep -q "ccxp-gh $STAMP" "$BATS_TEST_TMPDIR"/bin/ccxp-gh.rolled-back-*
  run bash "$U" verify; [ "$status" -eq 1 ]
  run bash "$U" detect; [ "$status" -eq 0 ]
  run bash "$U" questions; [ -n "$output" ]   # the owner is asked again
}

@test "rollback: sets a symlink aside as the link, and a second rollback is a no-op" {
  mv_target="$BATS_TEST_TMPDIR/real-ccxp-gh"; printf '#!/bin/sh\necho "ccxp-gh %s"\n' "$STAMP" > "$mv_target"; chmod 755 "$mv_target"
  ln -s "$mv_target" "$CCXP_GH_BIN"
  run bash "$U" rollback; [ "$status" -eq 0 ]
  [ ! -e "$CCXP_GH_BIN" ] && [ ! -L "$CCXP_GH_BIN" ]
  [ -f "$mv_target" ]
  n="$(ls "$BATS_TEST_TMPDIR/bin" | wc -l)"
  run bash "$U" rollback; [ "$status" -eq 0 ]
  [ "$(ls "$BATS_TEST_TMPDIR/bin" | wc -l)" -eq "$n" ]
}

@test "rollback: two rollbacks in the same second keep both set-aside files" {
  fake_binary 1; bash "$U" rollback
  fake_binary 2; bash "$U" rollback
  [ "$(ls "$BATS_TEST_TMPDIR/bin" | grep -c '^ccxp-gh\.rolled-back-')" -eq 2 ]
}

@test "rollback: a recorded skip survives (a rollback never reverses the owner's decline)" {
  bash "$U" answer install skip; bash "$U" rollback
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "migrate.sh sees the unit: due, listed with its title, and the nudge counts it" {
  run bash "$M" detect; [[ "$output" == *"7.17.0-ccxp-gh-install"* ]]
  run bash "$M" list; [[ "$output" == *$'7.17.0-ccxp-gh-install\tdue\t'* ]]
  run bash "$M" nudge; [[ "$output" == *"run /migrate"* ]]
  bash "$U" answer install skip
  run bash "$M" list; [[ "$output" == *$'7.17.0-ccxp-gh-install\tok\t'* ]]
}
