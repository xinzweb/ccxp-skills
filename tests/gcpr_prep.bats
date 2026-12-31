#!/usr/bin/env bats
# Tests for gcpr/scripts/gcpr-prep.sh (the mechanical prep behind /pr land and its
# alias /pr land) and the thin structure of land/SKILL.md. Offline: fixture git
# repos under $BATS_TEST_TMPDIR, the shared fake gh (GCPR_GH=gh resolves to the
# PATH shim). Nothing here commits to a real repo, pushes or opens a PR; the
# script has no such verb. Secret-looking strings are built at runtime.

load test_helper
PREP="$REPO_ROOT/gcpr/scripts/gcpr-prep.sh"
WRAP="$REPO_ROOT/land/SKILL.md"

setup() {
  R="$(make_fixture_repo "$BATS_TEST_TMPDIR/repo")"
  cd "$R"
  FX="$BATS_TEST_TMPDIR/ghfx"; mkdir -p "$FX"
  fake_gh "$FX"
  export GCPR_GH=gh
}

_prep() { run bash "$PREP" "$@"; }
_commit() { git add -A && git commit -q -m "$1"; }
_ghp() { printf 'ghp_'; printf 'a1B2c3D4e5%.0s' 1 2 3 4; }       # 4+40 chars
_aws() { printf 'AK''IA'; printf 'Q%.0s' $(seq 16); }

# ---- assess ----------------------------------------------------------------

@test "assess: clean main -> clean-main, exit 3, no gh call" {
  _prep assess
  [ "$status" -eq 3 ]
  [[ "$output" == *"STATE=clean-main"* ]]
  refute_calls "$FAKE_GH_LOG" '^pr list'
}

@test "assess: uncommitted changes -> dirty, exit 0, untracked counted" {
  echo x > new.txt; echo y >> dev/TODO/queue.md
  _prep assess
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATE=dirty"* ]]
  [[ "$output" == *"DIRTY=2"* ]]
}

@test "assess: dirty on a feature branch with no PR is still dirty" {
  git checkout -q -b feat-x; echo x > new.txt
  : > "$FX/pr_list_head_feat_x.txt"
  _prep assess
  [[ "$output" == *"STATE=dirty"* ]]
  [[ "$output" != *"PR="* ]]
}

@test "assess: feature branch with no commits ahead -> clean-no-commits, exit 3" {
  git checkout -q -b feat/x
  _prep assess
  [ "$status" -eq 3 ]
  [[ "$output" == *"STATE=clean-no-commits"* ]]
}

@test "assess: commits ahead and no PR -> ahead-no-pr" {
  git checkout -q -b feat-x; echo a > a.txt; _commit a
  : > "$FX/pr_list_head_feat_x.txt"
  _prep assess
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATE=ahead-no-pr"* ]]
  [[ "$output" == *"AHEAD=1"* ]]
  assert_calls "$FAKE_GH_LOG" '^pr list --head feat-x --state open'
  assert_calls "$FAKE_GH_LOG" '^pr list --head feat-x --state merged'
}

@test "assess: commits ahead and an existing PR -> ahead-pr:<n>" {
  git checkout -q -b feat-x; echo a > a.txt; _commit a
  echo 7 > "$FX/pr_list_head_feat_x.txt"
  _prep assess
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATE=ahead-pr:7"* ]]
  [[ "$output" == *"PR=7"* ]]
}

@test "assess: a gh failure is never read as 'no PR' (exit 4, STATE=unknown)" {
  git checkout -q -b feat-x; echo a > a.txt; _commit a
  export FAKE_GH_FAIL='^pr list'
  _prep assess
  [ "$status" -eq 4 ]
  [[ "$output" == *"STATE=unknown"* ]]
  [[ "$output" != *"ahead-no-pr"* ]]
}

@test "assess: detached HEAD, unknown base, bad flag and non-repo all exit 2" {
  git checkout -q --detach; _prep assess; [ "$status" -eq 2 ]
  git checkout -q main; _prep assess --base nope; [ "$status" -eq 2 ]
  _prep assess --bogus; [ "$status" -eq 2 ]
  _prep assess --base; [ "$status" -eq 2 ]
  cd "$BATS_TEST_TMPDIR" && mkdir plain && cd plain && _prep assess; [ "$status" -eq 2 ]
}

# ---- changed / lint -----------------------------------------------------------

@test "changed: resolves renames, skips deletions, lists untracked files individually" {
  mkdir -p dev/TODO dev/JOURNAL dev/PARKING docs
  echo a > docs/old.md; echo b > docs/gone.md; echo c > notes.txt
  _commit seed
  git mv docs/old.md docs/new.md; git rm -q docs/gone.md
  echo t > dev/TODO/T20000101-000001-x.md; echo j > dev/JOURNAL/j.md
  echo p > dev/PARKING/p.md; echo z >> notes.txt
  _prep changed md
  [ "$(printf '%s\n' "$output" | sort | paste -sd' ' -)" = "dev/JOURNAL/j.md dev/PARKING/p.md dev/TODO/T20000101-000001-x.md docs/new.md" ]
  _prep changed tasks
  [ "$(printf '%s\n' "$output" | sort | paste -sd' ' -)" = "dev/PARKING/p.md dev/TODO/T20000101-000001-x.md" ]
  _prep changed refs
  [ "$(printf '%s\n' "$output" | sort | paste -sd' ' -)" = "dev/JOURNAL/j.md dev/TODO/T20000101-000001-x.md" ]
}

@test "changed: paths with spaces survive, bad kind exits 2, no changes prints nothing" {
  _prep changed md; [ "$status" -eq 0 ]; [ -z "$output" ]
  mkdir -p "a b"; echo x > "a b/c d.md"
  _prep changed md; [ "$output" = "a b/c d.md" ]
  _prep changed bogus; [ "$status" -eq 2 ]
  _prep changed; [ "$status" -eq 2 ]
}

@test "lint: runs only over changed files and always exits 0 (check-then-continue)" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cp "$REPO_ROOT/tests/fixtures/lint-docs/fake-markdownlint-cli2.sh" "$BATS_TEST_TMPDIR/bin/markdownlint-cli2"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH" FAKE_MDL_CALLLOG="$BATS_TEST_TMPDIR/mdl.log"
  echo untouched > keep.md; _commit seed
  echo '# changed' > changed.md
  printf -- '---\nstatus: Open\n---\n\n# T20000101-000001: x\n' > dev/TODO/T20000101-000001-x.md
  _prep lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"LINT md=2 tasks=1 refs=1"* ]]
  grep -q 'changed.md' "$FAKE_MDL_CALLLOG"
  ! grep -q 'keep.md' "$FAKE_MDL_CALLLOG"
}

@test "lint: with nothing to lint prints zero counts and exits 0" {
  _prep lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"LINT md=0 tasks=0 refs=0"* ]]
}

# ---- branch-name ---------------------------------------------------------------

@test "branch-name: <type>/<slug>, lowercased, punctuation collapsed, 40 char cap" {
  _prep branch-name fix "Conan Profile: mismatch (arm64)!"
  [ "$output" = "fix/conan-profile-mismatch-arm64" ]
  _prep branch-name docs "$(printf 'word %.0s' $(seq 30))"
  [ "$status" -eq 0 ]
  slug="${output#docs/}"
  [ "${#slug}" -le 40 ]
  [[ "$slug" != *- ]]
}

@test "branch-name: unknown type, empty slug and missing text exit 2" {
  _prep branch-name wip hello; [ "$status" -eq 2 ]
  _prep branch-name fix '!!!'; [ "$status" -eq 2 ]
  _prep branch-name fix; [ "$status" -eq 2 ]
}

@test "branch-name --check: accepts a valid name, rejects the base, bad refs and leading dash" {
  _prep branch-name --check t63-conan-fix; [ "$status" -eq 0 ]
  _prep branch-name --check main; [ "$status" -eq 1 ]
  _prep branch-name --check master; [ "$status" -eq 1 ]
  _prep branch-name --check develop --base develop; [ "$status" -eq 1 ]
  _prep branch-name --check 'a b'; [ "$status" -eq 1 ]
  _prep branch-name --check 'a..b'; [ "$status" -eq 1 ]
  _prep branch-name --check -x; [ "$status" -eq 1 ]
  _prep branch-name --check; [ "$status" -eq 2 ]
}

# ---- review-flip -----------------------------------------------------------------

_task() { printf -- '---\nestimation: 1\nstatus: %s\n---\n\n# T20000101-000001: x\n\nstatus: In Progress in the body stays\n' "$1" > dev/TODO/T20000101-000001-x.md; }

@test "review-flip: In Progress -> Review, only in the frontmatter" {
  _task "In Progress"
  _prep review-flip T20000101-000001
  [ "$status" -eq 0 ]
  [[ "$output" == "FLIPPED dev/TODO/T20000101-000001-x.md" ]]
  grep -q '^status: Review$' dev/TODO/T20000101-000001-x.md
  grep -q '^status: In Progress in the body stays$' dev/TODO/T20000101-000001-x.md
}

@test "review-flip: --dry-run changes nothing" {
  _task "In Progress"
  _prep review-flip T20000101-000001 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == WOULD-FLIP* ]]
  grep -q '^status: In Progress$' dev/TODO/T20000101-000001-x.md
}

@test "review-flip: other statuses and a missing file are a no-op (exit 3)" {
  for s in Open Design Review Done; do
    _task "$s"
    _prep review-flip T20000101-000001
    [ "$status" -eq 3 ]
    grep -q "^status: $s\$" dev/TODO/T20000101-000001-x.md
  done
  _prep review-flip T20000101-000009
  [ "$status" -eq 3 ]
}

@test "review-flip: CRLF and quoted status values are handled" {
  printf -- '---\r\nstatus: "In Progress"\r\n---\r\n\r\n# x\r\n' > dev/TODO/T20000101-000001-x.md
  _prep review-flip T20000101-000001
  [ "$status" -eq 0 ]
  [ "$(sed -n 2p dev/TODO/T20000101-000001-x.md | tr -d '\r')" = "status: Review" ]
  [ "$(tr -cd '\r' < dev/TODO/T20000101-000001-x.md | wc -c | tr -d ' ')" -eq 5 ]
}

@test "review-flip: second run is a no-op; bad id and ambiguous match exit 2" {
  _task "In Progress"
  _prep review-flip T20000101-000001; [ "$status" -eq 0 ]
  _prep review-flip T20000101-000001; [ "$status" -eq 3 ]
  _prep review-flip T1; [ "$status" -eq 2 ]
  _prep review-flip; [ "$status" -eq 2 ]
  _task "In Progress"; cp dev/TODO/T20000101-000001-x.md dev/TODO/T20000101-000001-y.md
  _prep review-flip T20000101-000001; [ "$status" -eq 2 ]
}

# ---- secrets-check -----------------------------------------------------------------

@test "secrets-check: clean changes -> SECRETS=clean, exit 0" {
  echo "just prose, token rotation is documented elsewhere" > a.md
  echo "KEY=op://vault/item/field" > .env.tpl
  _prep secrets-check
  [ "$status" -eq 0 ]
  [[ "$output" == *"SECRETS=clean files=2"* ]]
}

@test "secrets-check: git cannot list the changes or the commits -> blocked, not clean (T20261230-204727)" {
  git checkout -q -b feat; echo x >a.md; _commit c
  mkdir -p "$BATS_TEST_TMPDIR/shim"
  printf '#!/usr/bin/env bash\ncase " $* " in *" $FAIL_GIT "*) exit 128 ;; esac\nexec %q "$@"\n' "$(command -v git)" >"$BATS_TEST_TMPDIR/shim/git"
  chmod +x "$BATS_TEST_TMPDIR/shim/git"
  local verb
  for verb in status rev-list diff-tree; do
    FAIL_GIT="$verb" PATH="$BATS_TEST_TMPDIR/shim:$PATH" run bash "$PREP" secrets-check --base main
    [ "$status" -eq 2 ]
    [[ "$output" == *"SECRETS=blocked"* ]]
    [[ "$output" != *"SECRETS=clean"* ]]
  done
}

@test "secrets-check: bytes that are no UTF-8 do not hide a password (T20261230-204727)" {
  local loc; loc="$(locale -a | grep -iE -m1 '^(C|en_US)\.utf-?8$')" || skip "no UTF-8 locale"
  printf 'password: caf\351-pass!word\n' >a.md
  # the system's own tools first: BSD sed stops at such a byte
  LC_ALL="$loc" PATH="/usr/bin:/bin:$PATH" _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"SECRETS=blocked"* ]]
}

@test "secrets-check: a staged .env is blocked by name" {
  echo "A=1" > .env; git add .env
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK .env env-file"* ]]
  [[ "$output" == *"SECRETS=blocked"* ]]
}

@test "secrets-check: credential-like names are blocked, templates and pubkeys are not" {
  mkdir -p .aws sub
  : > .aws/credentials; : > sub/server.pem; : > sub/id_ed25519; : > .env.production
  : > .env.example; : > sub/id_ed25519.pub; : > .env.tpl
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK .aws/credentials credential-file"* ]]
  [[ "$output" == *"BLOCK sub/server.pem key-or-state-file"* ]]
  [[ "$output" == *"BLOCK sub/id_ed25519 ssh-private-key"* ]]
  [[ "$output" == *"BLOCK .env.production env-file"* ]]
  [[ "$output" != *".env.example"* ]]
  [[ "$output" != *"id_ed25519.pub"* ]]
  [[ "$output" != *".env.tpl"* ]]
}

@test "secrets-check: token-shaped content is blocked with file:line and rule, never the value" {
  tok="$(_ghp)"; aws="$(_aws)"
  printf 'line1\nexport T=%s\n' "$tok" > a.sh
  printf 'k = %s\n' "$aws" > b.txt
  printf -- '-----BEGIN RSA PRIVATE %s-----\n' KEY > c.txt
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh:2 github-token"* ]]
  [[ "$output" == *"BLOCK b.txt:1 aws-access-key"* ]]
  [[ "$output" == *"BLOCK c.txt:1 private-key"* ]]
  [[ "$output" != *"$tok"* ]]
  [[ "$output" != *"$aws"* ]]
}

@test "secrets-check: slack token, jwt, url credentials and assigned secrets are blocked" {
  printf 'x=%s\n' "xoxb-$(printf '1234567890%.0s' 1 2)" > s.txt
  printf 'j=%s.%s.%s\n' "eyJ$(printf 'a%.0s' $(seq 12))" "eyJ$(printf 'b%.0s' $(seq 12))" "$(printf 'c%.0s' $(seq 12))" > j.txt
  printf 'u=https://user:%s@host.example/x\n' 'hunter2hunter2' > u.txt
  printf 'api_key: "%s"\n' "$(printf 'Ab3%.0s' $(seq 8))" > k.yaml
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"s.txt:1 slack-token"* ]]
  [[ "$output" == *"j.txt:1 jwt"* ]]
  [[ "$output" == *"u.txt:1 url-credentials"* ]]
  [[ "$output" == *"k.yaml:1 assigned-secret"* ]]
}

@test "secrets-check: placeholders and plain identifiers in assignments do not block" {
  printf 'token = ${GITHUB_TOKEN}\npassword: <your-password-here>\nsecret_name = some_long_identifier_name_here\nkey=op://v/i/f\n' > cfg.txt
  _prep secrets-check
  [ "$status" -eq 0 ]
}

@test "secrets-check: the staged (index) version is scanned even if the worktree copy was cleaned" {
  printf 'T=%s\n' "$(_ghp)" > a.sh; git add a.sh
  echo clean > a.sh
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh (index):1 github-token"* ]]
}

@test "secrets-check --base: committed files on the branch are scanned too" {
  git checkout -q -b feat-x
  printf 'T=%s\n' "$(_ghp)" > a.sh; _commit leak
  _prep secrets-check
  [ "$status" -eq 0 ]
  _prep secrets-check --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh:1 github-token"* ]]
}

@test "secrets-check: unscannable things fail closed (binary, symlink); media is name-checked only" {
  printf '\x00\x01\x02binary' > blob.dat
  printf '\x89PNG\x00\x01' > pic.png
  ln -s /etc/hosts link.txt
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK blob.dat unscannable-binary"* ]]
  [[ "$output" == *"BLOCK link.txt unscannable-symlink"* ]]
  [[ "$output" != *"pic.png"* ]]
}

@test "secrets-check: deleted files are skipped; no changes is clean; bad base and non-repo exit 2" {
  echo x > gone.txt; _commit seed; git rm -q gone.txt
  _prep secrets-check; [ "$status" -eq 0 ]
  _prep secrets-check --base nope; [ "$status" -eq 2 ]
  [[ "$output" == *"SECRETS=blocked"* ]]
  _prep secrets-check --bogus; [ "$status" -eq 2 ]
  cd "$BATS_TEST_TMPDIR" && mkdir plain && cd plain && _prep secrets-check
  [ "$status" -eq 2 ]
  [[ "$output" == *"SECRETS=blocked"* ]]
}

@test "secrets-check: runs from the repo root even when invoked from a subdirectory" {
  mkdir sub; printf 'T=%s\n' "$(_ghp)" > sub/a.sh
  cd sub
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK sub/a.sh:1 github-token"* ]]
  _prep changed md; [ "$status" -eq 0 ]
}

@test "secrets-check: a staged secret deleted from the worktree is still seen" {
  printf 'T=%s\n' "$(_ghp)" > a.sh; git add a.sh; rm a.sh
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh (index):1 github-token"* ]]
}

@test "secrets-check --base: a secret added in one commit and removed in a later one is flagged" {
  git checkout -q -b feat-x
  printf 'T=%s\n' "$(_ghp)" > a.sh; _commit leak
  echo clean > a.sh; _commit fix
  _prep secrets-check --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh ("* ]]
  [[ "$output" == *"github-token"* ]]
}

@test "a commit on local main that was never pushed is in the range of the checks (T20261230-407320)" {
  git clone -q --bare . "$BATS_TEST_TMPDIR/origin.git"
  git remote add origin "$BATS_TEST_TMPDIR/origin.git"
  git fetch -q origin
  printf 'T=%s\n' "$(_ghp)" > a.sh; _commit leak
  _prep assess
  [[ "$output" == *"STATE=ahead-no-pr"* ]]
  [[ "$output" == *"AHEAD=1"* ]]
  _prep secrets-check --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"BLOCK a.sh:1 github-token"* ]]
  git checkout -q -b feat-x
  printf 'Zorblax\n' > "$BATS_TEST_TMPDIR/names"
  echo "call Zorblax" > n.md; _commit note
  SENSITIVE_NAMES_DENYLIST_FILE="$BATS_TEST_TMPDIR/names" _prep sensitivity-check --base main
  [ "$status" -eq 1 ]
  [[ "$output" == *"HIT n.md:1"* ]]
}

@test "secrets-check: pgp key blocks, bearer tokens, short passwords with a symbol or digit, config credential files" {
  printf -- '-----BEGIN PGP PRIVATE KEY %s-----\n' BLOCK > p.txt
  printf 'Authorization: Bearer %s\n' "$(printf 'Zz9%.0s' $(seq 10))" > h.txt
  printf 'password = hunter2!\n' > pw.conf
  : > .npmrc; mkdir .docker; : > .docker/config.json
  _prep secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"p.txt:1 private-key"* ]]
  [[ "$output" == *"h.txt:1 bearer-token"* ]]
  [[ "$output" == *"pw.conf:1 assigned-password"* ]]
  [[ "$output" == *"BLOCK .npmrc credential-file"* ]]
  [[ "$output" == *"BLOCK .docker/config.json credential-file"* ]]
}

@test "secrets-check: hyphenated words ending in sk- (disk-, task-) and password placeholders do not block" {
  printf 'see disk-usage-monitoring-script-name and task-queue-operations-staging\npassword = get_password_from_env\npassword: $PASSWORD_VAR\npwd = <changeme>\nBearer <token>\n' > ok.txt
  _prep secrets-check
  [ "$status" -eq 0 ]
}

@test "secrets-check: a grep failure is a block, not a pass" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\nexit 2\n' > "$BATS_TEST_TMPDIR/bin/grep"; chmod +x "$BATS_TEST_TMPDIR/bin/grep"
  echo hello > a.txt
  # the stub only shadows grep for the scan; the file looks like text, so every rule errors
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run bash "$PREP" secrets-check
  [ "$status" -eq 1 ]
  [[ "$output" == *"unscannable"* ]]
}

@test "no verb moves HEAD, refs or the index (nothing is committed or pushed)" {
  git checkout -q -b feat-x; echo a > a.txt
  before="$(git rev-parse HEAD; git for-each-ref; git diff --cached --name-only)"
  echo "- s" > s.md
  for v in "assess" "lint" "secrets-check --base main" "body --summary-file s.md" "changed md"; do
    _prep $v
  done
  [ "$before" = "$(git rev-parse HEAD; git for-each-ref; git diff --cached --name-only)" ]
}

# ---- body -----------------------------------------------------------------------------

@test "body: always carries Summary, Pre-merge and Post-merge; empty sections become N/A" {
  printf -- '- adds the thing\n' > s.md
  _prep body --summary-file s.md
  [ "$status" -eq 0 ]
  [[ "$output" == "## Summary
- adds the thing

## Test plan

### Pre-merge
N/A

### Post-merge
N/A

Generated with [Claude Code](https://claude.com/claude-code)" ]]
}

@test "body: pre/post content is kept verbatim, blank-only files are N/A, trailing blanks trimmed" {
  printf -- '- one\n- two\n\n\n' > s.md
  printf -- '- [ ] bats green\n- [ ] review clean\n\n' > pre.md
  printf '   \n\n' > post.md
  _prep body --summary-file s.md --pre pre.md --post post.md
  [[ "$output" == *"### Pre-merge
- [ ] bats green
- [ ] review clean

### Post-merge
N/A"* ]]
  [[ "$output" == *"- two

## Test plan"* ]]
}

@test "body: --task-url is the first Summary line; --footer replaces the footer" {
  printf -- '- x\n' > s.md
  _prep body --summary-file s.md --task-url "https://github.com/o/r/blob/main/dev/TODO/T20000101-000001-x.md" --footer "custom footer"
  [[ "$output" == "## Summary
Task: https://github.com/o/r/blob/main/dev/TODO/T20000101-000001-x.md

- x"* ]]
  [[ "$output" == *"custom footer" ]]
  [[ "$output" != *"Generated with"* ]]
}

@test "body: empty or missing summary, bad task URL, unknown or valueless flag exit 2" {
  : > empty.md; printf 'x\n' > s.md
  _prep body --summary-file empty.md; [ "$status" -eq 2 ]
  _prep body --summary-file nope.md; [ "$status" -eq 2 ]
  _prep body; [ "$status" -eq 2 ]
  _prep body --summary-file s.md --task-url "javascript:alert(1)"; [ "$status" -eq 2 ]
  _prep body --summary-file s.md --task-url "https://a b"; [ "$status" -eq 2 ]
  _prep body --summary-file s.md --bogus x; [ "$status" -eq 2 ]
  _prep body --summary-file; [ "$status" -eq 2 ]
}

# ---- dispatch + safety -------------------------------------------------------------------

@test "unknown or missing verb exits 2 with usage" {
  _prep; [ "$status" -eq 2 ]
  _prep commit; [ "$status" -eq 2 ]
  [[ "$output" == *"usage:"* ]]
}

@test "the script has no commit, push or PR-create verb and never calls them" {
  ! grep -nE 'git (commit|push)|pr create|gh\.sh pr (create|merge)' "$PREP" | grep -v '^[0-9]*:#'
}

# ---- /pr land alias structure -----------------------------------------------------------------

@test "land/SKILL.md is a thin forwarder to /pr land with no workflow steps of its own" {
  grep -q '^name: land$' "$WRAP"
  grep -q 'deprecated alias for /pr land' "$WRAP"
  grep -q '_alias/notice.sh land pr land' "$WRAP"
  grep -q 'pr/verbs/land.md' "$WRAP"
  [ "$(wc -l < "$WRAP")" -le 25 ]
  ! grep -qE 'git (commit|push|checkout)|gh\.sh' "$WRAP"
}

@test "land/SKILL.md forwards arguments unchanged and the verb file exists" {
  grep -q 'Forward the arguments unchanged' "$WRAP"
  [ -f "$REPO_ROOT/pr/verbs/land.md" ]
}

@test "pr/verbs/land.md cites every gcpr-prep verb it relies on, and each exists in the script" {
  for v in assess lint branch-name review-flip secrets-check sensitivity-check body; do
    grep -q "gcpr-prep.sh $v" "$REPO_ROOT/pr/verbs/land.md"
    grep -qE "^ +$v\) " "$PREP"
  done
}

# ---- prepush: the gate before anything is published (T20261231-333234) ------

_glpat() { printf 'gl''pat-Ab12Cd34Ef56Gh78Ij90'; }
_feature() { git checkout -q -b feat-x; }

@test "prepush: a hand-made commit with a secret blocks, with file and rule, never the value" {
  _feature; echo "t=$(_ghp)" > conf.sh; _commit add
  echo ok > conf.sh; _commit remove
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK conf.sh"*"github-token"* && "$output" == *"PREPUSH=blocked"* ]]
  [[ "$output" != *"$(_ghp)"* ]]
}

@test "prepush: a secret in a commit message, the PR text or a GitLab token blocks" {
  _feature; git commit -q --allow-empty -m "tried $(_ghp)"
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"message:1 github-token"* ]]
  git reset -q --hard main
  echo "uses $(_glpat)" > "$BATS_TEST_TMPDIR/pr.md"
  _prep prepush --base main --message-file "$BATS_TEST_TMPDIR/pr.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"gitlab-token"* && "$output" != *"$(_glpat)"* ]]
}

@test "prepush: a name in a commit or in the PR text blocks" {
  _feature; echo "met Zorblax" > n.md; _commit note
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"HIT n.md:1"* && "$output" != *Zorblax* ]]
  git reset -q --hard main
  echo "for Zorblax" > "$BATS_TEST_TMPDIR/pr.md"
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main --message-file "$BATS_TEST_TMPDIR/pr.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "prepush: a check that cannot run blocks (bad base, unreadable text, wrong list path)" {
  _feature; echo a > a.txt; _commit a
  _prep prepush --base nope
  [ "$status" -eq 2 ]
  _prep prepush --base main --message-file "$BATS_TEST_TMPDIR/absent"
  [ "$status" -eq 2 ]
  SENSITIVE_NAMES_DENYLIST_FILE="$BATS_TEST_TMPDIR/absent" _prep prepush --base main
  [ "$status" -eq 2 ]
  [[ "$output" == *"PREPUSH=blocked"* ]]
}

@test "prepush: ordinary work passes: trailers, links, a merge of main, a dirty working file" {
  _feature
  printf 'const user = "x"\n# uses $GH_TOKEN from the environment\n' > a.sh
  git add -A
  git commit -q -m "fix: token handling" -m "Co-Authored-By: Someone <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01AbCdEfGhIjKlMnOpQrStUv"
  git checkout -q main; echo "t=$(_ghp)" > old.sh; _commit old-on-main
  git checkout -q feat-x; git merge -q --no-edit main
  echo "t=$(_ghp)" > not-committed.sh
  printf 'fix: token handling\n\nSet `GH_TOKEN` first.\n' > "$BATS_TEST_TMPDIR/pr.md"
  _prep prepush --base main --message-file "$BATS_TEST_TMPDIR/pr.md"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"PREPUSH=clean"* ]]
}

@test "prepush: only what the push adds is judged, not what a touched file already held" {
  printf 'one\nfixture=%s\n' "$(_ghp)" > tests.sh; echo 'a page' > secrets.md; _commit held-on-main
  _feature
  echo two >> tests.sh; echo more >> secrets.md; git mv tests.sh moved.sh; _commit touch
  echo 'another page' > credentials.md; _commit page
  _prep prepush --base main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  echo "t=$(_ghp)" >> moved.sh; _commit add
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK moved.sh ("*"):4 github-token"* ]] || { echo "$output"; return 1; }
}

@test "prepush: a new key, env or credentials file and a new binary are blocked by what they are" {
  _feature; : > credentials.json; : > .env.local; printf 'a\0b\n' > blob.bin; _commit files
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK credentials.json credential-file"* ]] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK .env.local env-file"* ]]
  [[ "$output" == *"BLOCK blob.bin ("*") unscannable-binary"* ]]
}

@test "prepush: a picture and a Latin-1 text pass under a UTF-8 locale" {
  _feature; printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\xff\xfe' > tiny.png; printf 'caf\xe9\n' > latin.txt; _commit files
  LANG=en_US.UTF-8 LC_ALL= _prep prepush --base main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "prepush: a git setting cannot hide added lines" {
  printf 'a\nb\nc\nd\ne\n' > f.txt; _commit held
  _feature; printf 'a\nnew\nb\nc\nd\nt=%s\ne\n' "$(_ghp)" > f.txt; _commit two
  git config diff.interHunkContext 5
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK f.txt ("*"):6 github-token"* ]] || { echo "$output"; return 1; }
}

@test "prepush: a data file that holds credentials is refused by name also when the base has it" {
  : > .netrc; : > secrets.yaml; : > secrets.py; _commit held
  _feature; echo 'x = 1' >> secrets.py; _commit code
  _prep prepush --base main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  echo 'login me' >> .netrc; echo 'k: v' >> secrets.yaml; _commit data
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK .netrc credential-file"* && "$output" == *"BLOCK secrets.yaml credential-file"* ]]
}

@test "prepush: a name in a file git calls binary, after a carriage return, or in the branch name" {
  _feature; printf '*.dat -diff\n' > .gitattributes; echo 'for Zorblax' > n.dat; _commit attr
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main
  [ "$status" -eq 1 ] && [[ "$output" == *"HIT n.dat:1"* ]] || { echo "$output"; return 1; }
  git reset -q --hard main
  printf 'progress\rfor Zorblax\n' > log.txt; _commit cr
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main
  [ "$status" -eq 1 ] && [[ "$output" == *"HIT log.txt:1"* ]] || { echo "$output"; return 1; }
  git reset -q --hard main
  git checkout -q -b fix/zorblax-outage; echo ok > ok.txt; _commit ok
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main
  [ "$status" -eq 1 ] && [[ "$output" == *"branch-name"* && "$output" != *zorblax* ]] || { echo "$output"; return 1; }
}

@test "prepush: hundreds of files take seconds, not minutes" {
  _feature
  local i
  for i in $(seq 1 400); do seq 1 60 > "f$i.txt"; done
  echo "t=$(_ghp)" >> f399.txt; _commit many
  SECONDS=0
  _prep prepush --base main
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == *"BLOCK f399.txt ("*"):61 github-token"* ]] || { echo "$output"; return 1; }
  [ "$SECONDS" -lt 60 ]
}

@test "prepush: a text file under a media name is read for names; a source file called secrets passes" {
  mkdir -p infra; : > infra/secrets.tf; _commit held
  _feature; echo '# comment' >> infra/secrets.tf; _commit code
  _prep prepush --base main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'scope\nfor Zorblax\n' > sow.pdf; _commit doc
  SENSITIVE_NAMES_DENYLIST=Zorblax _prep prepush --base main
  [ "$status" -eq 1 ] && [[ "$output" == *"HIT sow.pdf:2"* ]] || { echo "$output"; return 1; }
}

@test "land.md: every state that pushes goes through the prepush gate first" {
  local land="$REPO_ROOT/pr/verbs/land.md" gate push
  gate="$(grep -n 'gcpr-prep.sh prepush' "$land" | head -1 | cut -d: -f1)"
  push="$(grep -n '^git push' "$land" | head -1 | cut -d: -f1)"
  [ -n "$gate" ]
  [ -n "$push" ]
  [ "$gate" -lt "$push" ]
  # no state pushes past it: each one that pushes names step 5, which opens with the gate
  grep -E '^- \*\*`ahead-pr:<n>`\*\*' "$land" | grep -q 'step 5'
}
