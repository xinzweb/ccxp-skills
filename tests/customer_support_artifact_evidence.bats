#!/usr/bin/env bats
# Tests for customer-support/scripts/artifact_evidence.sh (T20261211-136729).
# curl, cloudsmith and the hub's partner-download-url.sh are all mocked; no
# registry is contacted. Tokens are obviously fake placeholders passed via env.

load test_helper
setup() {
  S="$REPO_ROOT/customer-support/scripts/artifact_evidence.sh"
  cd "$BATS_TEST_TMPDIR"
  mkdir -p bin
  # mock curl: reads `url = "..."` from stdin (-K -), answers from $CURL_CODES
  # (lines "<substring> <code>"), logs argv to curl.argv
  cat > bin/curl <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/curl.argv"
cfg="$(cat)"
for l in $(cat "$BATS_TEST_TMPDIR/codes" 2>/dev/null | tr ' ' '|'); do
  sub="${l%%|*}"; code="${l##*|}"
  if [[ "$cfg" == *"$sub"* ]]; then printf '%s' "$code"; exit 0; fi
done
printf '404'
MOCK
  cat > bin/cloudsmith <<'MOCK'
#!/usr/bin/env bash
echo "$*" >> "$BATS_TEST_TMPDIR/cloudsmith.log"
MOCK
  chmod +x bin/curl bin/cloudsmith
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  FAKE_TOKEN="FAKE-PLACEHOLDER-TOKEN-0000000000000000"
}

@test "verify-urls passes 200/302 and masks the token segment" {
  printf 'good 200\nmoved 302\n' > codes
  run bash -c "printf '%s\n' 'https://dl.example.test/$FAKE_TOKEN/o/r/good.rpm' 'https://dl.example.test/$FAKE_TOKEN/o/r/moved.rpm' | bash '$S' verify-urls"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK 200"* && "$output" == *"OK 302"* ]]
  [[ "$output" != *"$FAKE_TOKEN"* ]]
}

@test "verify-urls masks a token before a query and a password with an @ in it" {
  printf 'example 200\n' > codes
  run bash -c "printf '%s\n' 'https://dl.example.test/Ab12Cd34Ef56Gh78?x=1' 'https://user:pa@ssMadeUp99@dl.example.test/a.rpm' | bash '$S' verify-urls"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Ab12Cd34Ef56Gh78"* ]]
  [[ "$output" != *"ssMadeUp99"* ]]
}

@test "verify-urls fails when any URL is not 200/301/302" {
  printf 'good 200\n' > codes
  run bash -c "printf '%s\n' 'https://dl.example.test/x/good.rpm' 'https://dl.example.test/x/missing.rpm' | bash '$S' verify-urls"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL 404"* ]]
}

@test "verify-urls rejects http and empty input" {
  run bash -c "echo 'http://dl.example.test/a.rpm' | bash '$S' verify-urls"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not https"* ]]
  run bash -c "printf '' | bash '$S' verify-urls"
  [ "$status" -eq 1 ]
}

@test "verify-urls never puts the URL on curl's command line" {
  printf 'good 200\n' > codes
  run bash -c "echo 'https://dl.example.test/$FAKE_TOKEN/good.rpm' | bash '$S' verify-urls"
  [ "$status" -eq 0 ]
  run grep -q "$FAKE_TOKEN" curl.argv
  [ "$status" -ne 0 ]
}

@test "any --token flag is refused" {
  run bash "$S" resolve dir repo slug --token-x
  [ "$status" -eq 1 ]
  [[ "$output" == *"never a CLI argument"* ]]
}

@test "check-repo accepts a listed customer-visible repo" {
  CS_CUSTOMER_REPOS="acme/public-pkgs, acme/other" run bash "$S" check-repo acme/public-pkgs
  [ "$status" -eq 0 ]
}

@test "check-repo refuses an artifact outside the customer-visible repo" {
  CS_CUSTOMER_REPOS="acme/public-pkgs" run bash "$S" check-repo acme/internal-staging
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a customer-visible repo"* ]]
}

@test "check-repo refuses when the allow-list is not configured" {
  env -u CS_CUSTOMER_REPOS bash "$S" check-repo acme/x && return 1
  run env -u CS_CUSTOMER_REPOS bash "$S" check-repo acme/x
  [ "$status" -eq 1 ]
}

@test "bare-repo strips the owner" {
  run bash "$S" bare-repo acme/public-pkgs
  [ "$output" = "public-pkgs" ]
  run bash "$S" bare-repo public-pkgs
  [ "$output" = "public-pkgs" ]
}

@test "cp rejects owner/repo destination and suggests the bare name" {
  run bash "$S" cp acme/staging/abc123 acme/public-pkgs
  [ "$status" -eq 1 ]
  [[ "$output" == *"bare repo name"* && "$output" == *"public-pkgs"* ]]
  [ ! -f cloudsmith.log ]
}

@test "cp is a dry run by default and calls cloudsmith only when opted in" {
  run bash "$S" cp acme/staging/abc123 public-pkgs
  [ "$status" -eq 0 ]
  [[ "$output" == "DRY-RUN: cloudsmith cp acme/staging/abc123 public-pkgs" ]]
  [ ! -f cloudsmith.log ]
  CS_EVIDENCE_EXECUTE=1 run bash "$S" cp acme/staging/abc123 public-pkgs
  [ "$status" -eq 0 ]
  [ "$(cat cloudsmith.log)" = "cp acme/staging/abc123 public-pkgs" ]
}

@test "platform-check matches el8 against rhel 8 / rocky8" {
  run bash "$S" platform-check synxdb-4.5.4-1.el8.x86_64.rpm "RHEL 8"
  [ "$status" -eq 0 ]
  run bash "$S" platform-check synxdb-4.5.4-1.el8.x86_64.rpm rocky8
  [ "$status" -eq 0 ]
}

@test "platform-check flags an el9 artifact for an el8 issue" {
  run bash "$S" platform-check synxdb-4.5.4-1.el9.x86_64.rpm "centos 8"
  [ "$status" -eq 1 ]
  [[ "$output" == *"MISMATCH"* ]]
}

@test "platform-check handles ubuntu and reports unknown" {
  run bash "$S" platform-check synxdb_4.5.4_ubuntu22.04_amd64.deb "Ubuntu 22.04"
  [ "$status" -eq 0 ]
  run bash "$S" platform-check synxdb_4.5.4_ubuntu20.04_amd64.deb "Ubuntu 22.04"
  [ "$status" -eq 1 ]
  run bash "$S" platform-check mystery.tar.gz "RHEL 8"
  [ "$status" -eq 3 ]
}

@test "resolve bridges ENTITLEMENT_TOKEN to SYNX_PARTNER_TOKEN for the wrapped script" {
  mkdir -p hub/scripts/release
  cat > hub/scripts/release/partner-download-url.sh <<'MOCK'
#!/usr/bin/env bash
[[ -n "${SYNX_PARTNER_TOKEN:-}" ]] || exit 9
echo "https://dl.example.test/redacted/$1/$2"
MOCK
  ENTITLEMENT_TOKEN="$FAKE_TOKEN" run bash "$S" resolve hub synx/synxdb pkg-el8-slug
  [ "$status" -eq 0 ]
  [ "$output" = "https://dl.example.test/redacted/synx/synxdb/pkg-el8-slug" ]
}

@test "resolve reports a missing credential (exit 4) and a missing hub script" {
  mkdir -p hub/scripts/release
  echo 'echo x' > hub/scripts/release/partner-download-url.sh
  run env -u ENTITLEMENT_TOKEN bash "$S" resolve hub synx/synxdb slug1
  [ "$status" -eq 4 ]
  ENTITLEMENT_TOKEN="$FAKE_TOKEN" run bash "$S" resolve nohub synx/synxdb slug1
  [ "$status" -eq 1 ]
}

@test "usage error on unknown subcommand" {
  run bash "$S" bogus
  [ "$status" -eq 2 ]
}

@test "cp refuses option-looking arguments" {
  run bash "$S" cp --evil public-pkgs
  [ "$status" -eq 1 ]
  run bash "$S" cp acme/staging/abc -x
  [ "$status" -eq 1 ]
}
