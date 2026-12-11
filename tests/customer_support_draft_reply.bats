#!/usr/bin/env bats
# Tests for customer-support/scripts/draft_reply.sh (T20261211-367967).
# Fixtures only: neutral placeholder names, a throwaway draft dir, no gh and
# no network. The script never posts; there is nothing to mock beyond files.

load test_helper
setup() {
  SCRIPT="$REPO_ROOT/customer-support/scripts/draft_reply.sh"
  export CS_DRAFT_DIR="$BATS_TEST_TMPDIR/drafts"
  export CS_DENYLIST_FILE="$BATS_TEST_TMPDIR/denylist.txt"
  unset CS_DENY_TERMS CS_DENYLIST_REQUIRED
  printf '# placeholders\nAcme Widgets\nJane Placeholder\ninternal-repo-x\n' >"$CS_DENYLIST_FILE"
  CLEAN="$BATS_TEST_TMPDIR/clean.txt"
  printf 'Hello,\nYour package is ready: https://dl.example.test/pkg/abcdefghijklmnopqrstuvwxyz0123456789ABCD.rpm?token=zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz\nThanks.\n' >"$CLEAN"
}

_draft() { run bash "$SCRIPT" draft "$1" "$2"; }

@test "clean text drafts: prints a path, dir 700, file 600" {
  _draft issue-7 "$CLEAN"
  [ "$status" -eq 0 ]
  [ -f "$output" ]
  [ "$(stat -c %a "$output" 2>/dev/null || stat -f %Lp "$output")" = 600 ]
  [ "$(stat -c %a "$CS_DRAFT_DIR" 2>/dev/null || stat -f %Lp "$CS_DRAFT_DIR")" = 700 ]
  cmp -s "$output" "$CLEAN"
}

@test "long token inside an evidence URL is allowed; outside it fails" {
  run bash "$SCRIPT" lint "$CLEAN"; [ "$status" -eq 0 ]
  printf 'key abcdefghijklmnopqrstuvwxyz0123456789ABCD here\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"
  [ "$status" -eq 1 ]; [[ "$output" == *"long token"* ]]
}

@test "task ids fail" {
  printf 'Tracked as T20261211-367967 internally.\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"
  [ "$status" -eq 1 ]; [[ "$output" == *"task id"* ]]
}

@test "internal paths fail" {
  local p
  for p in '/Users/someone/x' '/home/someone/x' '~/notes' 'see dev/TODO/foo.md'; do
    printf '%s\n' "$p" >"$BATS_TEST_TMPDIR/t.txt"
    run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"
    [ "$status" -eq 1 ]; [[ "$output" == *"internal path"* ]]
  done
}

@test "deny-list terms fail case-insensitively and are masked in output" {
  printf 'Dear JANE placeholder, regards.\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"
  [ "$status" -eq 1 ]; [[ "$output" == *"deny-list term"* ]]
  [[ "$output" != *"Placeholder"* && "$output" != *"placeholder"* ]]
}

@test "CS_DENY_TERMS env supplies terms (comma separated)" {
  : >"$CS_DENYLIST_FILE"
  export CS_DENY_TERMS="Globex,Initech"
  printf 'about initech today\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"
  [ "$status" -eq 1 ]
}

@test "no deny-list: warns, still lints built-ins; REQUIRED=1 fails" {
  rm -f "$CS_DENYLIST_FILE"
  run bash "$SCRIPT" lint "$CLEAN"
  [ "$status" -eq 0 ]; [[ "$output" == *"NOT checked"* ]]
  CS_DENYLIST_REQUIRED=1 run bash "$SCRIPT" lint "$CLEAN"
  [ "$status" -eq 1 ]
}

@test "a failing draft writes nothing" {
  printf 'Acme Widgets will love it\n' >"$BATS_TEST_TMPDIR/t.txt"
  _draft issue-8 "$BATS_TEST_TMPDIR/t.txt"
  [ "$status" -eq 1 ]
  [ ! -e "$CS_DRAFT_DIR/issue-8.md" ]
}

@test "approval: unapproved fails, approved passes, edited after approval fails" {
  _draft issue-9 "$CLEAN"; f="$output"
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 1 ]; [[ "$output" == *"not approved"* ]]
  run bash "$SCRIPT" approve "$f"; [ "$status" -eq 0 ]
  [ "$(stat -c %a "$f.sha256" 2>/dev/null || stat -f %Lp "$f.sha256")" = 600 ]
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 0 ]
  echo "one more line" >>"$f"
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 1 ]; [[ "$output" == *"hash mismatch"* ]]
}

@test "a tampered sidecar does not approve" {
  _draft issue-10 "$CLEAN"; f="$output"
  bash "$SCRIPT" approve "$f" >/dev/null
  echo 0000 >"$f.sha256"
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 1 ]
}

@test "re-drafting clears the earlier approval" {
  _draft issue-11 "$CLEAN"; f="$output"
  bash "$SCRIPT" approve "$f" >/dev/null
  _draft issue-11 "$CLEAN"
  [ ! -e "$f.sha256" ]
}

@test "approve refuses a file that fails lint; check re-lints at post time" {
  printf 'ref T20261211-367967\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" approve "$BATS_TEST_TMPDIR/t.txt"; [ "$status" -eq 1 ]
  _draft issue-12 "$CLEAN"; f="$output"
  bash "$SCRIPT" approve "$f" >/dev/null
  printf 'Acme Widgets\n' >>"$CS_DENYLIST_FILE"
  printf 'x Acme Widgets\n' >>"$f"; bash "$SCRIPT" approve "$f" >/dev/null 2>&1 || true
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 1 ]
}

@test "script never invokes gh or posts (static)" {
  ! grep -Eq '(^|[^a-z_])gh[[:space:]]|curl|labels\.sh|transition\.sh' "$SCRIPT"
}

@test "bad usage exits 2" {
  run bash "$SCRIPT" bogus; [ "$status" -eq 2 ]
}
