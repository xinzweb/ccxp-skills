#!/usr/bin/env bats
# hooks/secret-guard.sh (+ secret-guard.py) -- PreToolUse(Bash) hook that denies
# command lines carrying a secret. Fake secrets are assembled from fragments so
# no real token-shaped literal sits in this file.

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  HOOK="$REPO_ROOT/hooks/secret-guard.sh"
  unset CCXP_ALLOW_SECRETS
  export CCXP_SECRET_GUARD_LOG="$BATS_TEST_TMPDIR/overrides.log"
  CWD="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$CWD"
  P1="gh""p_"; BODY="Ab12Cd34Ef56Gh78Ij90Kl12Mn34Op56"
  FAKE="${P1}${BODY}"
}

run_hook() {
  jq -n --arg c "$1" --arg d "${2:-$CWD}" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | "$HOOK"
}
decision() { jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$output"; }
reason() { jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$output"; }

assert_blocked() {
  run run_hook "$1"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ "$(decision)" = deny ] || { echo "expected deny: $1 (output: $output)"; return 1; }
}
assert_allowed() {
  run run_hook "$1"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ -z "$output" ] || { echo "expected silence: $1 (output: $output)"; return 1; }
}

@test "blocked: token-shaped literals" {
  assert_blocked "curl -H 'Authorization: token $FAKE' https://x.example"
  assert_blocked "echo xo""xb-123456789012-abcdefabcdef"
  assert_blocked "aws s3 ls AKI""AABCDEFGHIJKLMNOP"
  assert_blocked "export API_TOKEN=${BODY}"
  assert_blocked "git clone https://u:s3cretpass@host.example/r.git"
}

@test "blocked: secrets on the command line" {
  assert_blocked "tool --token abc123def456"
  assert_blocked "tool --password=hunter22"
  assert_blocked "tool --token \"\$GH_TOKEN\""
  assert_blocked "mysql password=hunter22"
  assert_blocked "curl -u admin:hunter22 https://x.example"
  assert_blocked "docker login -u me -p hunter22"
  assert_blocked "gh secret set FOO --body hunter22"
  assert_blocked "mysql -u root -phunter22 db"
}

@test "blocked: echo, env dumps, cat .env and set -x with secrets" {
  assert_blocked 'echo "$GITHUB_TOKEN"'
  assert_blocked 'printf %s "$DB_PASSWORD"'
  assert_blocked 'env'
  assert_blocked 'printenv'
  assert_blocked 'printenv API_TOKEN'
  assert_blocked 'env | grep -i token'
  assert_blocked 'cat .env'
  assert_blocked 'cat ./config/.env.production'
  assert_blocked 'set -x; curl -H "$API_TOKEN" https://x.example'
  assert_blocked 'true && bash -x deploy.sh "$DB_PASSWORD"'
}

@test "allowed: safe forms" {
  assert_allowed 'op run -- deploy.sh'
  assert_allowed 'docker login -u me --password-stdin <<< "$REGISTRY_TOKEN"'
  assert_allowed 'echo "$GITHUB_TOKEN" | docker login --password-stdin'
  assert_allowed 'tool --token-file /run/secrets/t'
  assert_allowed 'tool --token-file "$TOKEN_FILE"'
  assert_allowed 'op inject -i .env.tpl -o .env'
  assert_allowed 'cat .env.tpl'
  assert_allowed 'echo "$TOKEN_PATH"'
  assert_allowed 'env | grep -c PATH'
  assert_allowed 'printenv HOME'
  assert_allowed 'mkdir -p a/b && cp -p x y && ssh -p 22 host true'
  assert_allowed 'git commit -m "document token handling"'
  assert_allowed 'ls -la'
}

@test "deny message is masked, never echoes the value, and names a safe form" {
  run run_hook "curl -H 'Authorization: token $FAKE' https://x.example"
  [ "$(decision)" = deny ]
  msg="$(reason)"
  [[ "$msg" != *"$FAKE"* ]]
  [[ "$msg" != *"$BODY"* ]]
  [[ "$msg" == *"token-literal"* ]]
  [[ "$msg" == *"op run"* ]]
  run run_hook "tool --password=hunter22"
  [[ "$(reason)" != *hunter22* ]]
}

commit_allow() {
  git -C "$CWD" init -q
  git -C "$CWD" config user.email t@example.com; git -C "$CWD" config user.name t
  printf '%s\n' "$1" >"$CWD/.secret-guard-allow"
  git -C "$CWD" add .secret-guard-allow && git -C "$CWD" commit -q -m allow
}

@test "allow-list: committed rule-id:glob:reason entry allows and logs the hit" {
  commit_allow 'cmdline-secret:tool --password=*:fixture only'
  assert_allowed "tool --password=hunter22"
  grep -q 'allow-list rules=cmdline-secret' "$CCXP_SECRET_GUARD_LOG"
}

@test "allow-list: glob may contain colons; reason is taken after the last colon" {
  commit_allow 'cmdline-secret:curl -u admin:*:fixture'
  assert_allowed "curl -u admin:hunter22 https://x.example"
}

@test "allow-list: missing reason or wrong rule allows nothing" {
  commit_allow 'cmdline-secret:tool --password=*'
  assert_blocked "tool --password=hunter22"
  commit_allow 'echo-secret:tool --password=*:wrong rule'
  assert_blocked "tool --password=hunter22"
}

@test "allow-list: an untracked or locally modified file is ignored (agent cannot grant itself a pass)" {
  git -C "$CWD" init -q
  printf 'cmdline-secret:tool --password=*:self-granted\n' >"$CWD/.secret-guard-allow"
  assert_blocked "tool --password=hunter22"
  commit_allow 'echo-secret:nothing:x'
  printf 'cmdline-secret:tool --password=*:self-granted\n' >"$CWD/.secret-guard-allow"
  assert_blocked "tool --password=hunter22"
}

@test "an inherited SECRET_GUARD_REPORT_ONLY env var does not disable denies" {
  export SECRET_GUARD_REPORT_ONLY=1
  assert_blocked "tool --password=hunter22"
}

@test "no false positives on quoted text, grep patterns and BuildKit secrets" {
  assert_allowed 'git commit -m "fix --token handling"'
  assert_allowed 'echo "use --token foo"'
  assert_allowed 'grep -- --password docs.md'
  assert_allowed 'docker buildx build --secret id=npmrc,src=$HOME/.npmrc .'
  assert_allowed 'gh pr create --title t --body "mentions --password abc"'
}

@test "echo-secret: stderr echo, nested echo, lowercase names and here-strings are caught" {
  assert_blocked 'echo "$GH_TOKEN" 2>&1'
  assert_blocked 'echo $GH_TOKEN >&2'
  assert_blocked 'echo $GH_TOKEN | tee /dev/stderr'
  assert_blocked 'if true; then echo "$GH_TOKEN"; fi'
  assert_blocked '( echo $my_token )'
  assert_blocked 'echo "a; $GH_TOKEN"'
  assert_blocked 'cat <<< "$GH_TOKEN"'
  assert_blocked 'echo "$NPM_AUTH"'
  assert_allowed 'echo "$GH_TOKEN" > /tmp/t.file'
}

@test "quote-aware: prose in commit/PR text never trips the non-token rules" {
  assert_allowed "git commit -m 'never echo \$TOKEN'"
  assert_allowed 'git commit -m "docs: curl -u user:pass x"'
  assert_allowed 'gh pr create --body "avoid docker login -p secret"'
  assert_allowed 'git commit -m "docs: postgres://u:pw@host"'
  assert_allowed 'grep -rn "echo $TOKEN" .'
  assert_allowed 'echo "${TOKEN:+set}"'
  assert_allowed 'echo "$TOKENS_USED $TOKENIZER_X"'
  assert_allowed 'GOOGLE_APPLICATION_CREDENTIALS=service-account-key.json cmd'
  assert_allowed 'TOKEN_NAME=my-long-token-name-xyz cmd'
  assert_allowed 'AUTH_MODE=oauth2 npm test'
  assert_allowed 'GH_AUTH=enabled ./run.sh'
  assert_allowed 'PASSWORD_AUTH_ENABLED=disabled sshd'
}

@test "heredoc bodies are data: an apostrophe there does not hide a later flag" {
  assert_blocked "$(printf 'cat <<EOF > f\ndon'"'"'t\nEOF\ncmd --token abc123def456')"
  assert_allowed "$(printf 'git commit -F - <<EOF\nnever echo $TOKEN\nEOF')"
}

@test "pipes: a text command earlier in a pipeline does not hide a later secret flag" {
  assert_blocked 'echo x | gh auth login --token abc123def456'
  assert_blocked 'git log | xargs cmd --password hunter22'
  assert_blocked 'ssh host "cmd --password hunter22"'
  assert_blocked "bash -c 'cmd --token abc123def456'"
}

@test "more shapes: env prefix, -e NAME=literal, curl variants, .env readers, xtrace" {
  assert_blocked 'GH_TOKEN=abcdef123456 gh api user'
  assert_blocked 'AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY aws s3 ls'
  assert_allowed 'GOOGLE_APPLICATION_CREDENTIALS=/etc/keys/sa.json cmd'
  assert_blocked 'docker run -e POSTGRES_PASSWORD=mysecretpw img'
  assert_blocked 'curl -su admin:hunter22 https://x.example'
  assert_blocked 'curl --user=admin:hunter22 https://x.example'
  assert_blocked 'cat .env .env.local'
  assert_blocked 'cat .env.example .env'
  assert_blocked 'head -n 3 .env'
  assert_blocked 'grep PASSWORD .env'
  assert_blocked 'echo $TOKEN | base64'
  assert_blocked 'echo $TOKEN | sed s/a/b/'
  assert_blocked 'echo "a > b" $GH_TOKEN'
  assert_blocked 'set -o xtrace; curl -H "$API_TOKEN" x'
  assert_allowed 'cat .env.example'
  assert_allowed 'echo "$GH_TOKEN" | gh auth login --with-token'
}

@test "deny message shows a length for non-token values, never the value" {
  run run_hook "tool --password=hunter22"
  [[ "$(reason)" == *"(8 chars)"* ]]
  [[ "$(reason)" != *hunter* ]]
}

@test "override: CCXP_ALLOW_SECRETS=1 allows, logs rule ids and never the value" {
  export CCXP_ALLOW_SECRETS=1
  run run_hook "tool --password=hunter22"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -f "$CCXP_SECRET_GUARD_LOG" ]
  grep -q 'rules=cmdline-secret' "$CCXP_SECRET_GUARD_LOG"
  run grep -c hunter22 "$CCXP_SECRET_GUARD_LOG"
  [ "$output" = 0 ]
}

@test "override: a clean command logs nothing" {
  export CCXP_ALLOW_SECRETS=1
  run run_hook "ls"
  [ -z "$output" ]
  [ ! -s "$CCXP_SECRET_GUARD_LOG" ]
}

@test "fails open on unparsable input" {
  run bash -c "echo 'not json' | '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$(decision)" ]
}

@test "hooks.json registers secret-guard for the Bash matcher" {
  run jq -e '.hooks.PreToolUse[] | select(.matcher=="Bash") | .hooks[] | select(.command|test("secret-guard.sh"))' "$REPO_ROOT/hooks/hooks.json"
  [ "$status" -eq 0 ]
}

@test "lowercase pat is a plain word, not a token marker" {
  assert_allowed 'for pat in a b; do echo "$pat"; done'
  assert_allowed 'for pat in a b; do bash -x ./t.sh; echo $pat; done'
  assert_blocked 'echo "$PAT"'
  assert_blocked 'echo "$GH_PAT"'
  assert_blocked 'echo "$gh_pat"'
  assert_blocked 'echo "$github_pat"'
  assert_blocked 'echo "$GH_TOKEN"'
  assert_blocked "echo ${P1}${BODY}"
  assert_blocked "echo github_""pat_${BODY}${BODY}"
}

@test "heredoc script run in the same command is scanned like the command" {
  assert_blocked "$(printf 'cat > /tmp/s.sh <<EOF\necho "$GH_TOKEN"\nEOF\nbash /tmp/s.sh')"
  assert_blocked "$(printf 'bash <<EOF\necho "$GH_TOKEN"\nEOF')"
  assert_blocked "$(printf 'cat > s.sh <<EOF\ncurl --token abc123def456\nEOF\n. ./s.sh')"
  assert_blocked "$(printf 'sudo bash <<EOF\necho "$GH_TOKEN"\nEOF')"
  assert_blocked "$(printf 'ssh h python3.11 - <<EOF\nprint(1)\nEOF\nX=1 bash <<EOF\necho "$GH_TOKEN"\nEOF')"
  assert_allowed "$(printf 'cat > /tmp/s.sh <<EOF\necho hello\nEOF\nbash /tmp/s.sh')"
  assert_allowed "$(printf 'cat > notes.md <<EOF\nnever echo $GH_TOKEN\nEOF')"
}

@test "a here-string starts no heredoc: later lines are still checked (T20261230-407320)" {
  assert_blocked $'grep -q x <<< hello\ncat .env'
  assert_blocked $'wc -c <<<"hello"\nenv'
  assert_blocked $'read v <<<hello\necho "$GH_TOKEN"'
  assert_blocked $'cat <<< \'x\'\ntool --token abc123def456'
  assert_blocked $'tr a b <<< "$x"\nset -x; curl -H "$API_TOKEN" https://x.example'
}

@test "a quoted <<, a comment or a shift starts no heredoc either" {
  assert_blocked $'echo "write <<EOF first"\ncat .env'
  assert_blocked $'grep \'<<EOF\' s.sh\ncat .env'
  assert_blocked $'# usage: cmd <<EOF\ncat .env'
  assert_blocked $'n=$((1<<shift))\ncat .env'
  assert_blocked $'(( mask = 1<<shift ))\ncat .env'
  assert_blocked $'for((i=0;i<1<<n;i++)); do :; done\ncat .env'
  assert_blocked $'if((1<<shift)); then :; fi\ncat .env'
  assert_blocked $'echo $[1<<shift]\ncat .env'
}

@test "a heredoc inside a quoted -c script is still read as a script" {
  assert_blocked $'docker exec app sh -c \'sh <<EOF\ncat /app/.env\nEOF\''
  assert_blocked $'bash -c \'sh <<EOF\nprintenv\nEOF\''
  assert_blocked $'python3 t.py <<<y  # don\'t\nenv'
  local many="" i
  for i in $(seq 1 1200); do many+=$'bash t.sh <<<yes\n'; done
  assert_blocked "${many}printenv"
}

@test "a real heredoc body stays data after the new reading of the line" {
  assert_allowed $'cat > notes.md <<EOF\ncat .env\nEOF'
  assert_allowed $'cat <<-EOF > notes.md\n\tcat .env\n\tEOF'
  assert_allowed $'git commit -m "$(cat <<\'EOF\'\nfix: say "hi" then don\'t\ncat .env\nEOF\n)"'
  assert_allowed $'x="$(cat <<EOF\nit\'s ) odd\ncat .env\nEOF\n)"\necho ok'
  assert_allowed $'cat <<A <<B\ncat .env\nA\ncat .env\nB'
  assert_allowed $'grep -c x <<< "$y"\ncat > notes.md <<EOF\ncat .env\nEOF'
  assert_allowed $'echo it\\\'s here # don\'t\ncat > notes.md <<EOF\ncat .env\nEOF'
}

@test "heredoc scan: override log still names the rule ids" {
  run bash -c "CCXP_ALLOW_SECRETS=1 CCXP_SECRET_GUARD_LOG=$BATS_TEST_TMPDIR/o2.log '$HOOK' <<<'{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"bash <<EOF\\necho \\\"\$GH_TOKEN\\\"\\nEOF\"}}'"
  [ "$status" -eq 0 ]
  grep -q "echo-secret" "$BATS_TEST_TMPDIR/o2.log"
}

# --- quoted paths, comments, end words, wrappers (T20261231-333234) ---

@test "env file: a quoted path is read as a path" {
  assert_blocked 'cat ".env"'
  assert_blocked "cat './config/.env.production'"
  assert_blocked 'cat "$HOME/My Project/.env"'
  assert_blocked 'head -n 3 "${DIR}/.env"'
  assert_blocked 'grep PASSWORD "$APP/.env"'
  assert_blocked "sed -n '1,9p' \".env\""
  assert_blocked 'cat <".env"'
  assert_blocked 'cat .e"n"v'
}

@test "env file: ordinary quoted words and patterns that only mention it still pass" {
  assert_allowed 'cat "$HOME/notes/env.md"'
  assert_allowed 'cat "docs/how to load .env"'
  assert_allowed "grep -n '.env' .gitignore"
  assert_allowed "grep -rn '\\.env' src/"
  assert_allowed "grep -A 3 -e '.env' README.md"
  assert_allowed "rg -g '!node_modules' '.env' src"
  assert_allowed 'cat ".env.example"'
  assert_allowed 'cat .env.example > .env'
  assert_allowed 'cat defaults >> "$dir/.env"'
  assert_allowed "grep -q '^API_URL=' .env && echo set"
  assert_allowed 'grep -c = .env'
  assert_allowed "export \$(grep -v '^#' .env | xargs)"
  assert_allowed 'x=$(cat .env)'
  assert_allowed 'echo "see .env for the keys"'
}

@test "env file: everyday commands that print no value stay allowed" {
  assert_allowed 'source .env'
  assert_allowed 'set -a; . ./.env; set +a'
  assert_allowed 'docker compose --env-file .env up -d'
  assert_allowed '[ -f .env ] || cp .env.example .env'
  assert_allowed "sed -i 's/^PORT=.*/PORT=8080/' .env"
  assert_allowed 'grep -qxF .env .gitignore || echo .env >> .gitignore'
  assert_allowed $'cat > .env <<EOF\nPORT=8080\nEOF'
  assert_allowed "find . -name '.env' -not -path './node_modules/*'"
  assert_allowed 'grep -rn --exclude .env TOKEN .'
  assert_allowed "rg --hidden -g '!.env' TOKEN"
  assert_allowed "grep -o '^[A-Z_]*' .env"
  assert_allowed 'diff <(grep -o "^[A-Z_]*" .env | sort) <(grep -o "^[A-Z_]*" .env.example | sort)'
  assert_blocked "grep -o '^API_KEY=.*' .env"
  assert_blocked 'diff <(cat .env) <(cat .env.example)'
}

@test "an apostrophe in a comment opens no quote" {
  assert_blocked $'# see what\'s configured\ncat .env'
  assert_blocked $'ls # don\'t ask\nenv'
  assert_blocked $'true;# it\'s fine\necho "$GH_TOKEN"'
  assert_blocked $'cd x && # the repo\'s own\n  tool --password hunter22'
  assert_allowed $'# don\'t read cat .env here\nls'
  assert_allowed $'ls # the user\'s files, not $GH_TOKEN\necho done'
  assert_allowed $'echo "a # not a comment: it\'s text"\nls'
  assert_allowed $'echo "${#list[@]} $#"  # it\'s a count'
}

@test "a # that opens no comment hides nothing after it" {
  assert_blocked 'echo ${x:- # y}; cat .env'
  assert_blocked 'echo a\ #b; cat .env'
  assert_blocked 'echo `ls #`; cat .env'
  assert_blocked $'echo a\\\n#b; cat .env'
  assert_blocked 'echo a#b; env'
}

@test "a heredoc end word with a hyphen or a dot ends the body" {
  assert_blocked $'cat > n.md <<END-OF-NOTE\ntext\nEND-OF-NOTE\ncat .env'
  assert_blocked $'cat > n.md <<EOF.md\ntext\nEOF.md\necho "$GH_TOKEN"'
  assert_blocked $'cat > n.md <<\'END OF NOTE\'\ntext\nEND OF NOTE\nenv'
  assert_blocked $'bash <<END-SH\ncat .env\nEND-SH'
  assert_allowed $'cat > n.md <<END-OF-NOTE\ncat .env\nit\'s prose\nEND-OF-NOTE\nls'
  assert_allowed $'cat > n.md <<\\EOF\ncat .env\nEOF\nls'
}

@test "env file: reading it behind sudo, a keyword, a brace or an echoed substitution" {
  assert_blocked 'sudo cat .env'
  assert_blocked 'sudo -u app cat /srv/app/.env'
  assert_blocked 'if test -f .env; then cat .env; fi'
  assert_blocked 'for f in a b; do cat .env; done'
  assert_blocked '{ cat .env; }'
  assert_blocked '( cd app && cat .env )'
  assert_blocked 'time cat .env'
  assert_blocked 'FOO=1 cat .env'
  assert_blocked 'echo "$(cat .env)"'
  assert_blocked 'echo "keys: `cat .env`"'
  assert_blocked 'printf %s "$(grep KEY .env)"'
  assert_allowed 'sudo cp .env.example .env'
  assert_allowed 'if grep -q KEY .env; then echo yes; fi'
  assert_allowed 'echo "$(cat .env.example)"'
  assert_allowed 'echo "$(wc -l < .env)"'
  assert_allowed 'echo "$(grep -c = .env)"'
  assert_allowed 'echo "$(cat .env)" > copy.env'
  assert_allowed "echo '\$(cat .env)'"
}

@test "a GitLab token literal is refused" {
  assert_blocked "curl -H 'PRIVATE-TOKEN: gl""pat-Ab12Cd34Ef56Gh78Ij90' https://x.example"
}

@test "a ( or a << inside \${ } opens nothing, and a ' there is a character inside quotes" {
  assert_blocked $'echo "${name%% (*}"\ncat .env'
  assert_blocked $'x=${a[1<<2]}\ncat .env'
  assert_blocked $'echo "${x:-it\'s}" # don\'t\ncat .env'
  assert_allowed $'echo "${name%% (*}"\ncat <<EOF > notes.md\nenv\ncat .env\nEOF'
  assert_allowed $'echo "${x:-none yet (}"\ncat <<EOF > notes.md\ncat .env\nEOF'
  assert_allowed $'echo "${x#\'"\'}"\ncat <<EOF > notes.md\ncat .env\nEOF'
}

@test "a shift in a subscript opens no heredoc, and a redirect on a later line is not the group's" {
  assert_blocked $'a[1<<3]=x\ncat .env'
  assert_blocked $'a[1<<3]=x\nprintenv'
  assert_blocked $'( cd app; cat .env )\n> app.log'
  assert_allowed $'( cd app; cat .env ) > app.log'
}

@test "env file: grep -o of a key name shows no value, sed -i writing to the screen does" {
  assert_allowed 'for k in A B; do grep -m1 -o "^$k=" .env; done'
  assert_allowed "grep -o '^API_KEY=' .env"
  assert_blocked "grep -o '^API_KEY=.*' .env"
  assert_blocked "sed -i -e 's/a/b/' -e 'w /dev/stdout' .env"
}

@test "a # joined to a word by a continued line is no comment" {
  assert_blocked $'echo a\\\n#b; echo "$GH_TOKEN"'
  assert_blocked $'echo a\\\n#b; env'
  assert_allowed $'echo a \\\n# echo "$GH_TOKEN"'
}

@test "env file: an option that takes a value is not read as the pattern" {
  assert_allowed "grep -rn --include '*.py' '.env' src"
  assert_allowed "grep -rn --exclude-dir node_modules '.env' ."
  assert_allowed "rg --max-depth 2 '.env' src"
  assert_allowed "rg --sort path '.env' ."
  assert_allowed "rg --type-add 'web:*.html' '.env' ."
  assert_blocked "grep -r --include .env PASSWORD ."
  assert_blocked "grep -r --include=.env PASSWORD ."
  assert_allowed "rg --color never '.env' src"
  assert_allowed "rg -n --max-columns 200 '.env' ."
  assert_allowed "rg --threads 4 --encoding utf-8 '.env' ."
  assert_blocked "grep --color PASSWORD .env"
  assert_blocked "rg --color never PASSWORD .env"
  assert_blocked "rg -g .env PASSWORD ."
  assert_allowed "grep -rl --include .env PASSWORD ."
}

@test "env file: a read whose output shows no value is allowed" {
  assert_allowed "diff <(sed 's/=.*//' .env | sort) <(sed 's/=.*//' .env.example | sort)"
  assert_allowed "comm -23 <(grep -v '^#' .env.example | cut -d= -f1 | sort) <(grep -v '^#' .env | cut -d= -f1 | sort)"
  assert_allowed 'echo "lines: $(cat .env | wc -l)"'
  assert_allowed "echo \"keys: \$(grep -v '^#' .env | cut -d= -f1 | tr '\\n' ' ')\""
  assert_allowed "if cat .env | grep -q '^PORT='; then echo yes; fi"
  assert_allowed "if [ -f .env ]; then grep -v '^#' .env | cut -d= -f1; fi"
  assert_allowed 'if grep PASSWORD .env > /dev/null; then echo ok; fi'
  assert_allowed '! grep PORT .env >/dev/null && echo "PORT=3000" >> .env'
  assert_allowed "[ -f .env ] && { grep -v '^OLD=' .env > .env.new; mv .env.new .env; }"
  assert_allowed "{ grep -v '^OLD=' .env; echo NEW=1; } > .env.new"
  assert_allowed "( grep -v '^OLD=' .env; echo NEW=1 ) > .env.new"
  assert_allowed "sed 's/=.*/=<set>/' .env"
  assert_allowed "source <(grep -v '^#' .env)"
  assert_allowed "while IFS= read -r l; do export \"\$l\"; done < <(grep -v '^#' .env)"
}

@test "env file: a redirect or a pipe that still shows the values is refused" {
  assert_blocked 'cat .env 2>/dev/null'
  assert_blocked 'cat .env > /dev/stderr'
  assert_blocked 'cat .env >&2'
  assert_blocked 'cat .env | sort'
  assert_blocked 'cat .env | tee /dev/stderr | wc -l'
  assert_blocked "grep KEY .env | cut -d= -f2"
  assert_blocked "sed 's/=.*/&/' .env"
  assert_blocked '{ cat .env; } 2>/dev/null'
  assert_blocked "source <(cat .env); cat .env"
}

@test "env file: an echoed substitution over several lines is read too" {
  assert_blocked $'echo $(\ncat .env\n)'
  assert_blocked $'cat <<< "$(\ncat .env\n)"'
  assert_blocked $'echo "$(echo "$(cat .env)")"'
  assert_allowed $'echo "$(\ncat .env | wc -l\n)"'
}

@test "an empty brace expansion in a word does not turn the guard off (T20261231-959746)" {
  assert_blocked "echo '\${}'; sudo cat .env"
}

@test "a long chain of wrappers before an env file read is still refused (T20261231-959746)" {
  local w
  w="$(printf 'nice %.0s' $(seq 1 987))"
  assert_blocked "${w}cat .env"
}
