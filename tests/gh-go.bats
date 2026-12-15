#!/usr/bin/env bats
# Tests for the compiled gh/git wrapper (T20261020-231370, stage 2): the bash
# forwarders _gh/gh.sh / _gh/git.sh, `_gh/go/install.sh`, and the `ccxp-gh`
# binary black-box (explicit mode and argv[0]-implicit mode) against the
# shared fake gh/git fixtures. Logic-level coverage lives in _gh/go/*_test.go.
#
# The old awk/locale regression tests are moot: the binary reads
# `gh auth status --json hosts`, so no awk and no locale dependence exist.
#
# Binary tests are skipped when `go` is absent (CI's bats job installs Go via
# setup-go, so they run there and wherever Go is installed).

load test_helper

setup_file() {
  if command -v go >/dev/null 2>&1; then
    export GH_GO_BIN="$BATS_FILE_TMPDIR/ccxp-gh"
    bash "$REPO_ROOT/_gh/go/build.sh" "$GH_GO_BIN" >/dev/null
  fi
}

setup() {
  REAL_GIT="$(command -v git)"
  CWD_REPO="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$CWD_REPO"
  cd "$CWD_REPO"
  git init -q .
  git remote add origin https://github.com/owner/repo.git
  FAKEBIN="$BATS_TEST_TMPDIR/fakebin"
  mkdir -p "$FAKEBIN"
  cp "$REPO_ROOT/tests/fixtures/gh/fake-gh.sh" "$FAKEBIN/gh"
  chmod +x "$FAKEBIN/gh"
  CALLLOG="$BATS_TEST_TMPDIR/calllog"
  export TMPDIR="$BATS_TEST_TMPDIR" USER="bats-go-test"
  # Own PATH: no user-installed gh/git shim or link can leak in (a shim that
  # recursed into the fake git once hung this suite).
  local godir=""
  command -v go >/dev/null 2>&1 && godir="$(dirname "$(command -v go)"):"
  export PATH="$FAKEBIN:${godir}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
}

need_go() { [ -n "${GH_GO_BIN:-}" ] || skip "go not installed"; }

# fake git: intercepts only the final wrapped call (see fake-git.sh contract)
use_fake_git() {
  cp "$REPO_ROOT/tests/fixtures/git/fake-git.sh" "$FAKEBIN/git"
  chmod +x "$FAKEBIN/git"
}

# a fake ccxp-gh that just echoes its argv
fake_bin() {
  printf '#!/bin/sh\necho "GO-BINARY $*"\n' > "$BATS_TEST_TMPDIR/fake-bin"
  chmod +x "$BATS_TEST_TMPDIR/fake-bin"
}

# implicit mode: a dir with gh/git symlinks to the binary, a fake HOME with
# the repo under ~/workspace
implicit_setup() {
  need_go
  LINKS="$BATS_TEST_TMPDIR/links"
  mkdir -p "$LINKS" "$BATS_TEST_TMPDIR/fakehome/workspace"
  ln -s "$GH_GO_BIN" "$LINKS/gh"
  ln -s "$GH_GO_BIN" "$LINKS/git"
  export HOME="$BATS_TEST_TMPDIR/fakehome"
  rm -rf "$CWD_REPO"
  CWD_REPO="$HOME/workspace/repo"
  mkdir -p "$CWD_REPO"
  cd "$CWD_REPO"
  git init -q .
  git remote add origin https://github.com/owner/repo.git
  export PATH="$LINKS:$PATH"
}

# --- forwarders -----------------------------------------------------------------

@test "gh.sh forwarder: execs the binary with mode and args" {
  fake_bin
  CCXP_GH_BIN="$BATS_TEST_TMPDIR/fake-bin" run bash "$REPO_ROOT/_gh/gh.sh" pr list --state open
  [ "$output" = "GO-BINARY gh pr list --state open" ]
}

@test "git.sh forwarder: execs the binary with mode and args" {
  fake_bin
  CCXP_GH_BIN="$BATS_TEST_TMPDIR/fake-bin" run bash "$REPO_ROOT/_gh/git.sh" push origin x
  [ "$output" = "GO-BINARY git push origin x" ]
}

@test "forwarders: default binary path is ~/.local/bin/ccxp-gh (absolute, not PATH)" {
  fake_bin
  mkdir -p "$BATS_TEST_TMPDIR/fakehome/.local/bin"
  cp "$BATS_TEST_TMPDIR/fake-bin" "$BATS_TEST_TMPDIR/fakehome/.local/bin/ccxp-gh"
  HOME="$BATS_TEST_TMPDIR/fakehome" run bash "$REPO_ROOT/_gh/gh.sh" api user
  [ "$output" = "GO-BINARY gh api user" ]
}

@test "gh.sh forwarder: binary missing -> plain gh from PATH, args intact" {
  FAKE_GH_ACCOUNTS="alice" FAKE_GH_WRITE_OK="alice-token" FAKE_GH_CALLLOG="$CALLLOG"     CCXP_GH_BIN="$BATS_TEST_TMPDIR/nope" run bash "$REPO_ROOT/_gh/gh.sh" pr list
  [ "$status" -eq 1 ]
  grep -q '^pr list | GH_TOKEN=$' "$CALLLOG"
}

@test "git.sh forwarder: binary missing -> plain git from PATH" {
  use_fake_git
  REAL_GIT="$REAL_GIT" FAKE_GIT_CALLLOG="$CALLLOG" CCXP_GH_BIN="$BATS_TEST_TMPDIR/nope"     run bash "$REPO_ROOT/_gh/git.sh" push origin x
  [ "$output" = "ok" ]
  grep -q '^ARGV: push origin x$' "$CALLLOG"
}

@test "forwarders: sourcing them has no side effects and they never source anything" {
  run bash -c "source '$REPO_ROOT/_gh/gh.sh'; source '$REPO_ROOT/_gh/git.sh'; echo sourced"
  [ "$output" = "sourced" ]
  run grep -E '^[[:space:]]*(source|\.)[[:space:]]' "$REPO_ROOT/_gh/gh.sh" "$REPO_ROOT/_gh/git.sh"
  [ "$status" -ne 0 ]
}

@test "_session_gh reaches the binary through the forwarder" {
  fake_bin
  CCXP_GH_BIN="$BATS_TEST_TMPDIR/fake-bin" \
    run bash -c "source '$REPO_ROOT/_session/_lib.sh'; _session_gh api user"
  [ "$output" = "GO-BINARY gh api user" ]
}

# --- install.sh ----------------------------------------------------------------

@test "install.sh: builds, self-tests, installs, links gh/git, idempotent" {
  need_go
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out/ccxp-gh" --link-dir "$BATS_TEST_TMPDIR/links2"
  [ "$status" -eq 0 ]
  [[ "$output" == *"installed "* ]]
  [ -x "$BATS_TEST_TMPDIR/out/ccxp-gh" ]
  [ "$(readlink "$BATS_TEST_TMPDIR/links2/gh")" = "$BATS_TEST_TMPDIR/out/ccxp-gh" ]
  [ "$(readlink "$BATS_TEST_TMPDIR/links2/git")" = "$BATS_TEST_TMPDIR/out/ccxp-gh" ]
  run "$BATS_TEST_TMPDIR/out/ccxp-gh" version
  [[ "$output" == ccxp-gh\ * ]]
  # no temp leftovers; second run succeeds
  [ -z "$(ls "$BATS_TEST_TMPDIR/out" | grep tmp || true)" ]
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out/ccxp-gh" --link-dir "$BATS_TEST_TMPDIR/links2"
  [ "$status" -eq 0 ]
}

@test "install.sh: refuses to overwrite a regular file in --link-dir" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/links3"
  printf '#!/bin/sh\n' > "$BATS_TEST_TMPDIR/links3/gh"
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out3/ccxp-gh" --link-dir "$BATS_TEST_TMPDIR/links3"
  [ "$status" -ne 0 ]
  [[ "$output" == *"regular file"* ]]
  [ "$(cat "$BATS_TEST_TMPDIR/links3/gh")" = "#!/bin/sh" ]
}

@test "install.sh: a regular file for either name refuses before anything is linked or built" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/links4"
  printf '#!/bin/sh\n' > "$BATS_TEST_TMPDIR/links4/git"
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out4/ccxp-gh" --link-dir "$BATS_TEST_TMPDIR/links4"
  [ "$status" -ne 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/links4/gh" ]
  [ ! -e "$BATS_TEST_TMPDIR/out4/ccxp-gh" ]
}

@test "install.sh: refuses to repoint a link that is not a ccxp-gh binary (e.g. the real gh)" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/links7"
  ln -s /bin/ls "$BATS_TEST_TMPDIR/links7/gh"
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out7/ccxp-gh" --link-dir "$BATS_TEST_TMPDIR/links7"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not ccxp-gh"* ]]
  [ "$(readlink "$BATS_TEST_TMPDIR/links7/gh")" = "/bin/ls" ]
}

@test "install.sh: a relative --dest still gives absolute (non-dangling) links" {
  need_go
  cd "$BATS_TEST_TMPDIR"
  run bash "$REPO_ROOT/_gh/go/install.sh" --dest rel/ccxp-gh --link-dir "$BATS_TEST_TMPDIR/links5"
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/links5/gh" ]
  [ "$(readlink "$BATS_TEST_TMPDIR/links5/gh")" = "$BATS_TEST_TMPDIR/rel/ccxp-gh" ]
}

@test "install.sh: a failed build leaves no temp file and no installed binary" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/failbin"
  printf '#!/bin/sh\nexit 1\n' > "$BATS_TEST_TMPDIR/failbin/go"
  chmod +x "$BATS_TEST_TMPDIR/failbin/go"
  PATH="$BATS_TEST_TMPDIR/failbin:$PATH" run bash "$REPO_ROOT/_gh/go/install.sh" --dest "$BATS_TEST_TMPDIR/out6/ccxp-gh"
  [ "$status" -ne 0 ]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/out6")" ]
}

@test "forwarders: CCXP_GH_DEBUG=1 says so when the binary is missing" {
  CCXP_GH_DEBUG=1 CCXP_GH_BIN="$BATS_TEST_TMPDIR/nope" run bash "$REPO_ROOT/_gh/gh.sh" version
  [[ "$output" == *"ccxp-gh forwarder: no binary"* ]]
}

@test "install.sh: unknown argument is a usage error" {
  run bash "$REPO_ROOT/_gh/go/install.sh" --bogus
  [ "$status" -eq 2 ]
}

# --- implicit mode (argv[0] = gh|git) ---------------------------------------------

@test "implicit gh under ~/workspace picks the write-capable account" {
  implicit_setup
  FAKE_GH_ACCOUNTS="alice bob" FAKE_GH_PERM="alice-token:false bob-token:true" \
    FAKE_GH_WRITE_OK="bob-token" FAKE_GH_CALLLOG="$CALLLOG" run gh pr create --title t
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
  grep -q 'pr create --title t | GH_TOKEN=bob-token' "$CALLLOG"
}

@test "implicit gh outside ~/workspace is a transparent passthrough" {
  implicit_setup
  mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
  cd "$BATS_TEST_TMPDIR/elsewhere"
  git init -q .
  git remote add origin https://github.com/owner/repo.git
  FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" FAKE_GH_WRITE_OK="alice-token" \
    FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
  grep -q '^pr list | GH_TOKEN=$' "$CALLLOG"
  [ "$(grep -c 'auth' "$CALLLOG" || true)" -eq 0 ]
}

@test "implicit gh auth/config/version/no-args pass straight through" {
  implicit_setup
  for sub in "auth status" "config get x" "version" ""; do
    : > "$CALLLOG"
    FAKE_GH_ACCOUNTS="alice" FAKE_GH_CALLLOG="$CALLLOG" run gh $sub
    [ "$(grep -c 'auth token' "$CALLLOG" || true)" -eq 0 ]
    [ "$(grep -c 'api repos' "$CALLLOG" || true)" -eq 0 ]
  done
}

@test "implicit gh with a non-github origin passes straight through" {
  implicit_setup
  git remote set-url origin https://gitlab.com/owner/repo.git
  FAKE_GH_ACCOUNTS="alice" FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
  grep -q '^pr list | GH_TOKEN=$' "$CALLLOG"
}

@test "implicit gh: a failing picker falls through to the real gh, no 'no account' death" {
  implicit_setup
  FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="" FAKE_GH_WRITE_OK="x" FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
  [[ "$output" != *"no authenticated gh account"* ]]
  tail -1 "$CALLLOG" | grep -q '^pr list | GH_TOKEN=$'
}

@test "implicit gh: CCXP_GH_DEBUG=1 prints one note on fallback" {
  implicit_setup
  CCXP_GH_DEBUG=1 FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="" FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
  [[ "$output" == *"ccxp-gh: picker failed"* ]]
}

@test "implicit gh: sentinel set -> real gh directly, no picking" {
  implicit_setup
  CCXP_GH_ACTIVE=1 FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
  [ "$(wc -l < "$CALLLOG" | tr -d ' ')" -eq 1 ]
  grep -q '^pr list | GH_TOKEN=$' "$CALLLOG"
}

@test "implicit gh: gh link first on PATH is never exec'd by itself (no recursion)" {
  implicit_setup
  # only the link on PATH + the fake: a bare lookup would loop forever
  local t; t="$(command -v timeout || command -v gtimeout || true)"
  FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" FAKE_GH_WRITE_OK="alice-token" \
    FAKE_GH_CALLLOG="$CALLLOG" ${t:+$t 20} gh pr list
}

@test "implicit git push uses the picked account via env; status passes through" {
  implicit_setup
  use_fake_git
  REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice bob" FAKE_GH_PERM="alice-token:false bob-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run git push -u origin b
  [ "$output" = "ok" ]
  grep -q '^ENV_GH_TOKEN: bob-token$' "$CALLLOG"
  : > "$CALLLOG"
  REAL_GIT="$REAL_GIT" FAKE_GIT_CALLLOG="$CALLLOG" run git status
  grep -q '^ENV_GH_TOKEN: $' "$CALLLOG"
}

@test "implicit git: no account with access -> real git runs, config untouched" {
  implicit_setup
  use_fake_git
  REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="" FAKE_GIT_CALLLOG="$CALLLOG" run git push origin b
  [ "$output" = "ok" ]
  grep -q '^ENV_GH_TOKEN: $' "$CALLLOG"
  run "$REAL_GIT" config --local --get-all credential.helper
  [ "$status" -ne 0 ]
}

# --- binary: gh mode ----------------------------------------------------------

@test "go gh: picks the write-capable account and passes args through" {
  need_go
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice bob" FAKE_GH_PERM="alice-token:false bob-token:true" \
    FAKE_GH_WRITE_OK="bob-token" FAKE_GH_CALLLOG="$CALLLOG" \
    run "$GH_GO_BIN" gh pr create --title t
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
  grep -q 'pr create --title t | GH_TOKEN=bob-token' "$CALLLOG"
}

@test "go gh: self-heals a stale cached read-only pick" {
  need_go
  printf 'owner/repo\talice\n' > "$BATS_TEST_TMPDIR/.gh-account-cache-bats-go-test"
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice bob" FAKE_GH_PERM="alice-token:false bob-token:true" \
    FAKE_GH_WRITE_OK="bob-token" FAKE_GH_CALLLOG="$CALLLOG" \
    run "$GH_GO_BIN" gh pr create --title t
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
  [ "$(grep -c 'pr create' "$CALLLOG")" -eq 2 ]
  run cat "$BATS_TEST_TMPDIR/.gh-account-cache-bats-go-test"
  [ "$output" = "owner/repo	bob" ]
}

@test "go gh: does not retry a non-permission failure; exit code preserved" {
  need_go
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_GENERIC_FAIL=1 FAKE_GH_CALLLOG="$CALLLOG" \
    run "$GH_GO_BIN" gh pr view 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"HTTP 500"* ]]
  [ "$(grep -c 'pr view' "$CALLLOG")" -eq 1 ]
}

@test "go gh: no account with access -> same error message as the bash wrapper" {
  need_go
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="" \
    run "$GH_GO_BIN" gh api repos/owner/repo
  [ "$status" -eq 1 ]
  [ "$output" = "gh.sh: no authenticated gh account has access to owner/repo (try: gh auth login)" ]
}

@test "go gh: no origin remote -> same error message" {
  need_go
  git remote remove origin
  PATH="$FAKEBIN:$PATH" run "$GH_GO_BIN" gh pr list
  [ "$status" -eq 1 ]
  [ "$output" = "gh.sh: no github 'origin' remote in $PWD" ]
}

@test "go gh: old gh without --json -> clear upgrade error, not 'no access'" {
  need_go
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_NO_JSON=1 run "$GH_GO_BIN" gh pr list
  [ "$status" -eq 1 ]
  [[ "$output" == *"does not support"* ]]
}

@test "go gh: awk/locale independence — works with a broken awk on PATH and LC_ALL=C" {
  need_go
  printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/awk"; chmod +x "$FAKEBIN/awk"
  PATH="$FAKEBIN:$PATH" LC_ALL=C FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_WRITE_OK="alice-token" run "$GH_GO_BIN" gh pr list
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

# --- binary: git mode ---------------------------------------------------------

@test "go git: execs git with GH_TOKEN in env, never argv" {
  need_go
  use_fake_git
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice bob" \
    FAKE_GH_PERM="alice-token:false bob-token:true" FAKE_GIT_CALLLOG="$CALLLOG" \
    run "$GH_GO_BIN" git push -u origin some-branch
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
  run grep '^ARGV: ' "$CALLLOG"
  [ "$output" = "ARGV: push -u origin some-branch" ]
  run grep '^ENV_GH_TOKEN: ' "$CALLLOG"
  [ "$output" = "ENV_GH_TOKEN: bob-token" ]
}

@test "go git: wires repo-local credential helper and insteadOf" {
  need_go
  use_fake_git
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run "$GH_GO_BIN" git fetch origin
  [ "$status" -eq 0 ]
  run "$REAL_GIT" config --local --get-all credential.helper
  [[ "$output" == *"!gh auth git-credential"* ]]
  run "$REAL_GIT" config --local --get-all 'url.https://github.com/.insteadOf'
  [[ "$output" == *"git@github.com:"* ]]
  # idempotent: second run leaves exactly one helper entry
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run "$GH_GO_BIN" git fetch origin
  [ "$("$REAL_GIT" config --local --get-all credential.helper | grep -c 'gh auth git-credential')" -eq 1 ]
}

# Parity with the bash wrapper's -R/--repo/GH_REPO target (T20261211-106051).
@test "go gh: -R picks and caches the account for that slug, outside any repo" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
  cd "$BATS_TEST_TMPDIR/elsewhere"
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_WRITE_OK="alice-token" FAKE_GH_CALLLOG="$CALLLOG" \
    run "$GH_GO_BIN" gh pr view 1 -R target/repo
  [ "$status" -eq 0 ]
  grep -q '^api repos/target/repo ' "$CALLLOG"
  run cat "$BATS_TEST_TMPDIR/.gh-account-cache-bats-go-test"
  [ "$output" = "target/repo	alice" ]
}

@test "go gh: GH_REPO names the target; no flag and no repo still dies on origin" {
  need_go
  mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
  cd "$BATS_TEST_TMPDIR/elsewhere"
  GH_REPO=env/repo PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_WRITE_OK="alice-token" FAKE_GH_CALLLOG="$CALLLOG" run "$GH_GO_BIN" gh pr view 1
  [ "$status" -eq 0 ]
  grep -q '^api repos/env/repo ' "$CALLLOG"
  PATH="$FAKEBIN:$PATH" run "$GH_GO_BIN" gh pr view 1
  [ "$status" -eq 1 ]
  [[ "$output" == "gh.sh: no github 'origin' remote in "* ]]
}

@test "go gh: the token never appears in its own output or errors" {
  need_go
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_WRITE_OK="alice-token" run "$GH_GO_BIN" gh pr list
  [ "$output" = "ok" ]
  PATH="$FAKEBIN:$PATH" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GH_GENERIC_FAIL=1 run "$GH_GO_BIN" gh pr list
  [[ "$output" != *alice-token* ]]
}

# Parity with the bash wrapper's global options and alias hosts (T20261211-329948).
@test "go git: -C dir push uses dir's origin and wires dir's config, not PWD's" {
  need_go
  use_fake_git
  OTHER="$BATS_TEST_TMPDIR/other"
  mkdir -p "$OTHER" "$BATS_TEST_TMPDIR/elsewhere"
  "$REAL_GIT" -C "$OTHER" init -q .
  "$REAL_GIT" -C "$OTHER" remote add origin https://github.com/other-owner/other-repo.git
  cd "$BATS_TEST_TMPDIR/elsewhere"   # not a repo: a PWD lookup would die
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run "$GH_GO_BIN" git -C "$OTHER" push origin main
  [ "$status" -eq 0 ]
  run grep '^ARGV: ' "$CALLLOG"
  [ "$output" = "ARGV: -C $OTHER push origin main" ]
  run grep '^ENV_GH_TOKEN: ' "$CALLLOG"
  [ "$output" = "ENV_GH_TOKEN: alice-token" ]
  run "$REAL_GIT" -C "$OTHER" config --local --get-all credential.helper
  [ "$status" -eq 0 ]
}

@test "go git: -c k=v fetch keeps its -c args and still picks the account" {
  need_go
  use_fake_git
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run "$GH_GO_BIN" git -c core.foo=bar fetch origin
  [ "$status" -eq 0 ]
  run grep '^ARGV: ' "$CALLLOG"
  [ "$output" = "ARGV: -c core.foo=bar fetch origin" ]
  run grep '^ENV_GH_TOKEN: ' "$CALLLOG"
  [ "$output" = "ENV_GH_TOKEN: alice-token" ]
}

@test "go git: alias-host origin runs plain git, no token, remote and config untouched" {
  need_go
  use_fake_git
  "$REAL_GIT" remote set-url origin git@github-work:owner/repo.git
  PATH="$FAKEBIN:$PATH" REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run "$GH_GO_BIN" git push origin main
  [ "$status" -eq 0 ]
  run grep '^ARGV: ' "$CALLLOG"
  [ "$output" = "ARGV: push origin main" ]
  run grep '^ENV_GH_TOKEN: ' "$CALLLOG"
  [ "$output" = "ENV_GH_TOKEN: " ]
  [ "$("$REAL_GIT" remote get-url origin)" = "git@github-work:owner/repo.git" ]
  run "$REAL_GIT" config --local --get-all credential.helper
  [ "$status" -ne 0 ]
  run "$REAL_GIT" config --local --get-all 'url.https://github.com/.insteadOf'
  [ "$status" -ne 0 ]
}

@test "implicit git: alias-host origin is routed, then runs plain git without a token" {
  implicit_setup
  use_fake_git
  "$REAL_GIT" remote set-url origin git@github-work:owner/repo.git
  REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run git push origin b
  [ "$output" = "ok" ]
  grep -q '^ENV_GH_TOKEN: $' "$CALLLOG"
}

@test "implicit gh: alias-host and mixed-case github.com origins are routed" {
  implicit_setup
  for url in git@github-work:owner/repo.git git@GitHub.com:owner/repo.git; do
    git remote set-url origin "$url"
    : > "$CALLLOG"
    FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" FAKE_GH_WRITE_OK="alice-token" \
      FAKE_GH_CALLLOG="$CALLLOG" run gh pr list
    [ "$output" = "ok" ]
    grep -q 'pr list | GH_TOKEN=alice-token' "$CALLLOG"
  done
}

@test "implicit git -C <non-github repo> push is a passthrough; -C <github repo> picks" {
  implicit_setup
  use_fake_git
  OTHER="$BATS_TEST_TMPDIR/other"
  mkdir -p "$OTHER"
  "$REAL_GIT" -C "$OTHER" init -q .
  "$REAL_GIT" -C "$OTHER" remote add origin https://gitlab.com/o/r.git
  REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run git -C "$OTHER" push origin b
  grep -q '^ENV_GH_TOKEN: $' "$CALLLOG"
  : > "$CALLLOG"
  REAL_GIT="$REAL_GIT" FAKE_GH_ACCOUNTS="alice" FAKE_GH_PERM="alice-token:true" \
    FAKE_GIT_CALLLOG="$CALLLOG" run git -C "$CWD_REPO" push origin b
  grep -q '^ENV_GH_TOKEN: alice-token$' "$CALLLOG"
}

@test "go: usage error on bad mode" {
  need_go
  run "$GH_GO_BIN" nope
  [ "$status" -eq 2 ]
  [[ "$output" == *usage* ]]
}
