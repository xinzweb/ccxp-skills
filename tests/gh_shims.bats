#!/usr/bin/env bats
# Tests for the versioned PATH shim templates in _gh/shims/ (T20261211-329948).
# Hermetic: HOME is a temp dir, CCXP_GIT/CCXP_GH are stub scripts that only
# print what they were routed, the real git/gh are stubs on PATH.

load test_helper

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  WS="$HOME/workspace/proj"
  BIN="$BATS_TEST_TMPDIR/bin"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$WS" "$BIN" "$STUBS"
  REAL_GIT_BIN="$(command -v git)"
  cat > "$STUBS/git" <<STUB
#!/usr/bin/env bash
exec "$REAL_GIT_BIN" "\$@"
STUB
  printf '#!/usr/bin/env bash\necho "REAL gh $*"\n' > "$STUBS/gh"
  chmod +x "$STUBS"/*
  # stub wrappers the shims route to
  printf '#!/usr/bin/env bash\necho "ROUTED git $*"\n' > "$BATS_TEST_TMPDIR/git.sh"
  printf '#!/usr/bin/env bash\necho "ROUTED gh $*"\n' > "$BATS_TEST_TMPDIR/gh.sh"
  sed -e "s|@CCXP_GIT@|$BATS_TEST_TMPDIR/git.sh|" "$REPO_ROOT/_gh/shims/git.tmpl" > "$BIN/git"
  sed -e "s|@CCXP_GH@|$BATS_TEST_TMPDIR/gh.sh|" "$REPO_ROOT/_gh/shims/gh.tmpl" > "$BIN/gh"
  chmod +x "$BIN/git" "$BIN/gh"
  export PATH="$BIN:$STUBS:$PATH"
  export TMPDIR="$BATS_TEST_TMPDIR"
  cd "$WS"
  "$REAL_GIT_BIN" init -q .
  "$REAL_GIT_BIN" remote add origin https://github.com/o/r.git
}

@test "git shim: plain github.com origin routes push (unchanged behavior)" {
  run git push origin main
  [ "$output" = "ROUTED git push origin main" ]
}

@test "git shim: alias-host origin routes push" {
  "$REAL_GIT_BIN" remote set-url origin git@github-work:o/r.git
  run git push origin main
  [ "$output" = "ROUTED git push origin main" ]
}

@test "git shim: git -C dir push routes using dir's origin" {
  OTHER="$BATS_TEST_TMPDIR/other"
  mkdir -p "$OTHER"
  "$REAL_GIT_BIN" -C "$OTHER" init -q .
  "$REAL_GIT_BIN" -C "$OTHER" remote add origin git@github-work:o/r.git
  run git -C "$OTHER" push origin main
  [ "$output" = "ROUTED git -C $OTHER push origin main" ]
}

@test "git shim: git -c k=v fetch routes" {
  run git -c core.x=y fetch origin
  [ "$output" = "ROUTED git -c core.x=y fetch origin" ]
}

@test "git shim: status passes through to real git" {
  run git status --short
  [ "$status" -eq 0 ]
  [[ "$output" != ROUTED* ]]
}

@test "git shim: non-github origin is not routed" {
  "$REAL_GIT_BIN" remote set-url origin git@gitlab.com:o/r.git
  run git push --dry-run origin main
  [[ "$output" != ROUTED* ]]
}

@test "git shim: GIT_SHIM_ALIAS_HOSTS allowlists a custom alias host" {
  "$REAL_GIT_BIN" remote set-url origin git@mykey:o/r.git
  GIT_SHIM_ALIAS_HOSTS="mykey other-*" run git push origin main
  [ "$output" = "ROUTED git push origin main" ]
}

@test "git shim: mixed-case github.com origin routes" {
  "$REAL_GIT_BIN" remote set-url origin https://GitHub.com/o/r.git
  run git push origin main
  [ "$output" = "ROUTED git push origin main" ]
}

@test "git shim: alias glob is not expanded against files in the cwd" {
  touch other-file.txt
  "$REAL_GIT_BIN" remote set-url origin git@other-x:o/r.git
  GIT_SHIM_ALIAS_HOSTS="other-*" run git push origin main
  [ "$output" = "ROUTED git push origin main" ]
}

@test "git shim: outside ~/workspace is a passthrough" {
  D="$BATS_TEST_TMPDIR/outside"
  mkdir -p "$D"; cd "$D"
  "$REAL_GIT_BIN" init -q .
  "$REAL_GIT_BIN" remote add origin https://github.com/o/r.git
  run git status --short
  [[ "$output" != ROUTED* ]]
  [ "$status" -eq 0 ]
}

@test "gh shim: github.com and alias-host origins route, others pass through" {
  run gh pr list
  [ "$output" = "ROUTED gh pr list" ]
  "$REAL_GIT_BIN" remote set-url origin git@github-work:o/r.git
  run gh pr list
  [ "$output" = "ROUTED gh pr list" ]
  "$REAL_GIT_BIN" remote set-url origin git@gitlab.com:o/r.git
  run gh pr list
  [ "$output" = "REAL gh pr list" ]
  run gh auth status
  [ "$output" = "REAL gh auth status" ]
}

# A test that exports REAL_GIT for its fake git ran that fake forever when the shim reused the name (T20261214-184374).
@test "git shim: a caller's exported REAL_GIT reaches the real git unchanged" {
  printf '#!/usr/bin/env bash\necho "REAL_GIT=${REAL_GIT:-}"\n' > "$STUBS/git"
  REAL_GIT=/caller/git run git status
  [ "$output" = "REAL_GIT=/caller/git" ]
}

@test "gh shim: a caller's exported REAL_GH reaches the real gh unchanged" {
  printf '#!/usr/bin/env bash\necho "REAL_GH=${REAL_GH:-}"\n' > "$STUBS/gh"
  REAL_GH=/caller/gh run gh auth status
  [ "$output" = "REAL_GH=/caller/gh" ]
}

@test "install.sh renders both shims for this checkout into a temp dir" {
  run bash "$REPO_ROOT/_gh/shims/install.sh" "$BATS_TEST_TMPDIR/rendered"
  [ "$status" -eq 0 ]
  grep -q "CCXP_GIT=\"$REPO_ROOT/_gh/git.sh\"" "$BATS_TEST_TMPDIR/rendered/git"
  grep -q "CCXP_GH=\"$REPO_ROOT/_gh/gh.sh\"" "$BATS_TEST_TMPDIR/rendered/gh"
  [ -x "$BATS_TEST_TMPDIR/rendered/git" ]
  ! grep -q '@CCXP_' "$BATS_TEST_TMPDIR/rendered/git" "$BATS_TEST_TMPDIR/rendered/gh"
}
