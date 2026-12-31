#!/usr/bin/env bats
# secrets-check/scripts/secrets-check.sh -- pre-PR secret-handling check.

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SC="$REPO_ROOT/secrets-check/scripts/secrets-check.sh"
  FX="$BATS_TEST_TMPDIR/fx"
  mkdir -p "$FX"
  git -C "$FX" init -q -b main
  git -C "$FX" config user.email t@example.com
  git -C "$FX" config user.name t
  echo base >"$FX/a.txt"
  git -C "$FX" add -A && git -C "$FX" commit -q -m base
  git -C "$FX" checkout -q -b feature
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  unset SENSITIVE_NAMES_DENYLIST SENSITIVE_NAMES_DENYLIST_FILE SENSITIVE_PII_EMAIL_ALLOW
  FAKE="gh""p_Ab12Cd34Ef56Gh78Ij90Kl12Mn34Op56"
}

@test "fallback: clean diff passes" {
  echo "hello" >"$FX/b.txt"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 0 ]
  [[ "$output" == *clean* ]]
}

@test "fallback: seeded fake token fails and the value is never printed" {
  echo "curl -H 'Authorization: token $FAKE' x" >"$FX/b.sh"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" == *"token-literal"* ]]
  [[ "$output" != *"$FAKE"* ]]
  [[ "$output" != *"Ab12Cd34"* ]]
}

@test "fallback: a diff driver or forced colour does not turn the diff into nothing (T20261230-204727)" {
  echo "curl -H 'Authorization: token $FAKE' x" >"$FX/b.sh"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  git config color.ui always
  run bash "$SC" main
  [ "$status" -eq 1 ]
  git config --unset color.ui
  git config diff.external true
  run bash "$SC" main
  [ "$status" -eq 1 ]
}

@test "fallback: a diff that cannot be read is not clean (T20261230-204727)" {
  echo hello >"$FX/b.txt"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  mkdir -p "$BATS_TEST_TMPDIR/shim"
  printf '#!/usr/bin/env bash\n[ "$1" != diff ] || exit 128\nexec %q "$@"\n' "$(command -v git)" >"$BATS_TEST_TMPDIR/shim/git"
  chmod +x "$BATS_TEST_TMPDIR/shim/git"
  PATH="$BATS_TEST_TMPDIR/shim:$PATH" run bash "$SC" main
  [ "$status" -eq 2 ]
  [[ "$output" != *"clean (fallback"* ]]
}

@test "fallback: an untracked file is read whatever its name, and one that cannot be read is not clean (T20261230-204727)" {
  echo "token: $FAKE" >"$FX/café.txt"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [ "$(id -u)" != 0 ] || skip "root reads any file"
  echo hello >café.txt
  echo "token: $FAKE" >locked.txt; chmod 000 locked.txt
  run bash "$SC" main
  chmod 600 locked.txt
  [ "$status" -eq 2 ]
  [[ "$output" != *"clean (fallback"* ]]
}

@test "fallback: bytes that are no UTF-8 do not hide a token (T20261230-204727)" {
  local loc; loc="$(locale -a | grep -iE -m1 '^(C|en_US)\.utf-?8$')" || skip "no UTF-8 locale"
  cd "$FX"
  printf 'caf\351 x %s\n' "$FAKE" >a.txt
  LC_ALL="$loc" run bash "$SC" main
  [ "$status" -eq 1 ]
  printf '%s \351\n' "$FAKE" >a.txt; git add -A; git commit -q -m c
  LC_ALL="$loc" run bash "$SC" main
  [ "$status" -eq 1 ]
  printf '\0\200\377\n%s\n' "$FAKE" >blob.bin
  git reset -q --hard main
  LC_ALL="$loc" run bash "$SC" main
  [ "$status" -eq 1 ]
}

@test "fallback: a quoted secret assignment is found, in a file of any name (T20261230-407320)" {
  cd "$FX"
  local v="s3cr""3tV4lue9xQ" short="hunter""2!x9" line
  local slashed="/K7x/$v"
  for line in "password = \"$v\"" "API_KEY='$v'" "const token: string = \`$v\`;" "  \"client_secret\": \"$v\"," \
      "  apiKey: '$v'" "DB_PASSWORD := \"$v\"" "os.environ['GH_TOKEN'] = '$v'" "'secretKey' => '$v'" "password='$short'" \
      "const apiKey string = \"$v\"" "token: string | null = \"$v\"" "password: Optional[str] = \"$v\"" "const API_KEY: &str = \"$v\";" \
      "password = b\"$v\"" "client_secret = r'$v'" "Password = @\"$v\";" "{\"body\": \"{\\\"password\\\": \\\"$v\\\"}\"}" \
      "os.getenv(\"API_KEY\", \"$v\")" "process.env.TOKEN || \"$v\"" "define('DB_PASSWORD', '$v');" "tokenValue = \"$v\"" \
      "aws_secret_access_key = \"$slashed\"" "password = \"\$$short\""; do
    printf '%s\n' "$line" >配置.py
    run bash "$SC" main
    [ "$status" -eq 1 ] || { echo "not flagged: $line"; return 1; }
    [[ "$output" == *"quoted-secret"* ]] || { echo "other rule: $line"; return 1; }
    [[ "$output" != *"$v"* ]]
  done
}

@test "fallback: ordinary quoted text beside a secret-like name is not flagged" {
  cd "$FX"
  printf '%s\n' \
    'password = "$DB_PASSWORD_2024"' 'token = "${{ secrets.GITHUB_TOKEN_2 }}"' 'password: "<your-password-1>"' \
    'token_file = "/run/secrets/token2"' 'TOKEN_PATH="~/.config/x1/token"' 'secret_name = "prod-db-secret-v2"' \
    'token_url = "https://x.example/oauth2/token"' 'tokenizer = "bert-base-uncased-v2"' 'password_field = "user_password_1"' \
    'if token == "abc123def456":' 'password = "correct horse 9"' 'api_key_env = "OPENAI_KEY_V2"' 'secret = "changeme-please"' \
    'token = "{token_from_login_1}"' 'password = "........1a"' \
    'token_encoding = "cl100k_base"' 'token_model = "gpt-4-turbo"' 'secret_arn = "arn:aws:secretsmanager:x1"' \
    'secret_key_ref: "app-secrets-v2"' 'secret_version = "version-2"' 'client_secret_resource = "projects/p1/secrets/s"' \
    'TOKEN_TTL="3600seconds"' 'password_reset_template = "reset_v2.html"' 'pwd = "C:\\work\\proj1"' \
    'api_key = "YOUR_API_KEY_V1"' 'password = "#{ENV_PW_2}"' 'token = "$HOME/.token2"' 'secret = "$(cat s1.txt)"' >ok.py
  run bash "$SC" main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "fallback: a scan that fails is not clean" {
  cd "$FX"
  echo hello >b.txt
  mkdir -p "$BATS_TEST_TMPDIR/shim"
  printf '#!/bin/sh\nexit 2\n' >"$BATS_TEST_TMPDIR/shim/grep"; chmod +x "$BATS_TEST_TMPDIR/shim/grep"
  PATH="$BATS_TEST_TMPDIR/shim:$PATH" run bash "$SC" main
  [ "$status" -eq 2 ]
  [[ "$output" != *"clean (fallback"* ]]
}

@test "fallback: an untracked binary file alone does not fail the check" {
  cd "$FX"
  printf '\0\200\377binary' >pic.bin
  local loc; loc="$(locale -a | grep -iE -m1 '^(C|en_US)\.utf-?8$')" || loc=C
  LC_ALL="$loc" run bash "$SC" main
  [ "$status" -eq 0 ]
}

@test "uses the repo lint when scripts/lint-secret-handling.sh exists" {
  mkdir -p "$FX/scripts"
  printf '#!/usr/bin/env bash\necho "repo-lint ran: $*"\nexit 0\n' >"$FX/scripts/lint-secret-handling.sh"
  git -C "$FX" add -A; git -C "$FX" commit -q -m lint
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo-lint ran: --diff main"* ]]
}

@test "the repo lint's failing exit code is propagated" {
  mkdir -p "$FX/scripts"
  printf '#!/usr/bin/env bash\nexit 1\n' >"$FX/scripts/lint-secret-handling.sh"
  git -C "$FX" add -A; git -C "$FX" commit -q -m lint
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
}

@test "usage: unresolvable base and non-git dir exit 2" {
  cd "$FX"
  run bash "$SC" nope-ref
  [ "$status" -eq 2 ]
  cd "$BATS_TEST_TMPDIR"
  run bash "$SC" main
  [ "$status" -eq 2 ]
}

@test "fallback: an uncommitted and an untracked fake token are both caught" {
  echo "x" >"$FX/tracked.txt"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  echo "token $FAKE" >>"$FX/tracked.txt"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" != *"$FAKE"* ]]
  git -C "$FX" checkout -q -- tracked.txt
  echo "token $FAKE" >"$FX/new-untracked.txt"
  run bash "$SC" main
  [ "$status" -eq 1 ]
}

@test "repo lint mode warns that uncommitted changes are not covered" {
  mkdir -p "$FX/scripts"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$FX/scripts/lint-secret-handling.sh"
  git -C "$FX" add -A; git -C "$FX" commit -q -m lint
  echo dirty >"$FX/dirty.txt"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 0 ]
  [[ "$output" == *"uncommitted changes"* ]]
}

@test "names: synthetic alias list from outside the repo flags a hit, prints alias not term" {
  printf '# private\nZorblax Ltd => customer A\n' >"$BATS_TEST_TMPDIR/aliases"
  export SENSITIVE_NAMES_DENYLIST_FILE="$BATS_TEST_TMPDIR/aliases"
  echo "call with zorblax ltd tomorrow" >"$FX/n.md"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT n.md:1"* ]]
  [[ "$output" == *'use "customer A"'* ]]
  [[ "$output" != *[Zz]orblax* ]]
}

@test "names: default list file under XDG_CONFIG_HOME is read" {
  mkdir -p "$XDG_CONFIG_HOME/ccxp"
  printf 'Zorblax Ltd\n' >"$XDG_CONFIG_HOME/ccxp/sensitive-aliases"
  echo "Zorblax Ltd" >"$FX/n.md"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT n.md:1"* ]]
}

@test "names: PII e-mail flagged, reserved domains allowed, address never printed" {
  printf 'ok a@example.com b@x.test\n' >"$FX/ok.md"
  printf 'mail %s now\nid %s\n' "jdoe@acme-corp"".io" "123-45""-6789" >"$FX/pii.md"
  git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT pii.md:1 ("*"[pii:email]"* ]]
  [[ "$output" == *"HIT pii.md:2 ("*"[pii:ssn]"* ]]
  [[ "$output" != *"ok.md"* ]]
  [[ "$output" != *acme-corp* ]]
  [[ "$output" != *jdoe* ]]
}

@test "names: no list configured -> skipped warning, still exit 0 on a clean diff" {
  echo hello >"$FX/b.txt"; git -C "$FX" add -A; git -C "$FX" commit -q -m c
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 0 ]
  [[ "$output" == *"names=skipped"* ]]
  [[ "$output" == *"NOT checked"* ]]
}

# --- every commit, the index, and where (T20261231-333234) ---

_fx_commit() { git -C "$FX" add -A && git -C "$FX" commit -q -m "$1"; }

@test "fallback: a token committed and removed by a later commit is reported, with its file" {
  echo "x $FAKE" >"$FX/b.sh"; _fx_commit add
  echo "x" >"$FX/b.sh"; _fx_commit remove
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"token-literal: b.sh:1 (commit "* ]] || { echo "$output"; return 1; }
  [[ "$output" != *"$FAKE"* ]]
}

@test "fallback: a staged token is reported although the working file was changed after staging" {
  echo "x $FAKE" >"$FX/b.sh"; git -C "$FX" add b.sh
  echo "x" >"$FX/b.sh"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"token-literal: b.sh:1 (staged)"* ]] || { echo "$output"; return 1; }
}

@test "fallback: a finding names file and line" {
  printf 'ok\n' >"$FX/one.sh"
  printf 'first\nx %s\n' "$FAKE" >"$FX/dir two.sh"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ]
  [[ "$output" == *"token-literal: dir two.sh:2"* ]] || { echo "$output"; return 1; }
  [[ "$output" != *"index"* ]]
}

@test "fallback: an added line that starts with + or ++ is read, staged, committed or not" {
  printf '+%s\n' "$FAKE" >"$FX/plus.txt"; git -C "$FX" add plus.txt
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  _fx_commit plus
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  printf '++ %s\n' "$FAKE" >>"$FX/a.txt"
  git reset -q --hard main
  printf '++ %s\n' "$FAKE" >>"$FX/a.txt"
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "fallback: a token in a commit message, and a GitLab token in any file, are reported" {
  git -C "$FX" commit -q --allow-empty -m "used $FAKE to test"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"commit message"* && "$output" != *"$FAKE"* ]] || { echo "$output"; return 1; }
  git reset -q --hard main
  echo "use gl""pat-Ab12Cd34Ef56Gh78Ij90 here" >notes.md
  run bash "$SC" main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "fallback: main merged into the branch does not report what main already holds" {
  git -C "$FX" checkout -q main
  echo "x $FAKE" >"$FX/old.sh"; _fx_commit old
  git -C "$FX" checkout -q feature
  echo hello >"$FX/b.txt"; _fx_commit mine
  git -C "$FX" merge -q --no-edit main
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "names: a deny-list whose path is wrong is not clean (T20261231-333234)" {
  export SENSITIVE_NAMES_DENYLIST_FILE="$BATS_TEST_TMPDIR/absent"
  cd "$FX"
  run bash "$SC" main
  [ "$status" -eq 2 ]
  [[ "$output" == *"deny-list-unreadable"* ]]
}
