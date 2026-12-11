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
  unset CS_DENYLIST_FILE; export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/nocfg"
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
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 0 ]
  printf 'Globex Placeholder\n' >>"$CS_DENYLIST_FILE"
  printf 'about globex placeholder\n' >>"$CLEAN"
  cp "$CLEAN" "$f"; shasum -a 256 "$f" 2>/dev/null | cut -d' ' -f1 >"$f.sha256" || sha256sum "$f" | cut -d' ' -f1 >"$f.sha256"
  run bash "$SCRIPT" check "$f"; [ "$status" -eq 1 ]; [[ "$output" == *"lint failed at post time"* ]]
}

@test "URLs do not hide task ids, paths or deny-list terms" {
  local t="$BATS_TEST_TMPDIR/t.txt" u
  for u in 'https://x.test/T20261211-367967' 'https://x.test/?c=Acme+Widgets-internal-repo-x' \
           'https://x.test/dev/TODO/a.md' 'https://x.test,Acme Widgets'; do
    printf '%s\n' "$u" >"$t"
    run bash "$SCRIPT" lint "$t"; [ "$status" -eq 1 ] || { echo "passed: $u"; false; }
  done
}

@test "lowercase task ids and whitespace-wrapped deny-list names fail" {
  printf 'see t20261211-367967\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"; [ "$status" -eq 1 ]
  printf 'Acme\n   Widgets rocks\n' >"$BATS_TEST_TMPDIR/t.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/t.txt"; [ "$status" -eq 1 ]
}

@test "an explicitly set but missing deny-list file is an error" {
  CS_DENYLIST_FILE="$BATS_TEST_TMPDIR/typo.txt" run bash "$SCRIPT" lint "$CLEAN"
  [ "$status" -eq 1 ]; [[ "$output" == *"not a file"* ]]
}

@test "an unreadable file fails closed instead of passing empty" {
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/does-not-exist.txt"; [ "$status" -eq 2 ]
}

@test "an unreadable deny-list file fails closed" {
  [ "$(id -u)" -ne 0 ] || skip "root can read mode-000 files"
  chmod 000 "$CS_DENYLIST_FILE"
  run bash "$SCRIPT" lint "$CLEAN"
  chmod 600 "$CS_DENYLIST_FILE"
  [ "$status" -eq 1 ]; [[ "$output" == *"cannot read deny-list"* ]]
}

@test "refs that differ only in punctuation get distinct drafts" {
  _draft "a/b" "$CLEAN"; one="$output"
  _draft "a_b" "$CLEAN"; two="$output"
  [ "$one" != "$two" ]
}

@test "script never invokes gh or posts (static)" {
  ! grep -Eq '(^|[^a-z_])gh[[:space:]]|curl|labels\.sh|transition\.sh' "$SCRIPT"
}

@test "bad usage exits 2" {
  run bash "$SCRIPT" bogus; [ "$status" -eq 2 ]
}

@test "lint refuses a cs-delivered marker or any HTML comment (no forged marker via a draft)" {
  printf 'Done.\n<!-- cs-delivered -->\n' >"$BATS_TEST_TMPDIR/m.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/m.txt"
  [ "$status" -eq 1 ]
  [[ "$output" == *"hidden marker"* ]]
  printf 'Hello <!-- note --> there\n' >"$BATS_TEST_TMPDIR/c.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/c.txt"
  [ "$status" -eq 1 ]
}

@test "lint does not flag ordinary words or URLs containing cs-" {
  printf 'See https://docs-x.example/specs-based/page and the metrics-driven notes.\n' >"$BATS_TEST_TMPDIR/ok.txt"
  run bash "$SCRIPT" lint "$BATS_TEST_TMPDIR/ok.txt"
  [ "$status" -eq 0 ]
}
