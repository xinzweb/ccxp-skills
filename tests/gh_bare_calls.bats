#!/usr/bin/env bats
# T20261215-624512: skills, scripts and tests call bare `gh` / `git` (the owner's
# ccxp-gh links pick the account under ~/workspace; a runner uses GH_TOKEN). The
# bash forwarders _gh/gh.sh, _gh/git.sh and the _gh/shims/ templates are gone, and
# no call site may point at them again. This replaces the retired idea of a lint
# that forbids bare gh/git (T20261016-278922): bare is the rule now.

load test_helper


@test "the bash forwarders and shim templates are gone" {
  [ ! -e "$REPO_ROOT/_gh/gh.sh" ]
  [ ! -e "$REPO_ROOT/_gh/git.sh" ]
  [ ! -e "$REPO_ROOT/_gh/shims" ]
}

@test "no live file refers to the removed forwarders or shims" {
  cd "$REPO_ROOT"
  run bash -c "_f() { git ls-files -z | tr '\\0' '\\n' | grep -v '^dev/' | grep -v '^tests/gh_bare_calls.bats\$'; }; _f | xargs grep -nE '_gh/(gh|git)\\.sh|_gh/shims' 2>/dev/null || true"
  [ -z "$output" ] || { printf 'live reference(s) to removed wrappers:\n%s\n' "$output" >&2; false; }
}

@test "no script runs gh or git through bash with a _gh path or a GH_SH/GIT_SH variable" {
  cd "$REPO_ROOT"
  run bash -c "git ls-files -z | tr '\\0' '\\n' | grep -v '^dev/' | grep -v '^tests/gh_bare_calls.bats\$' | xargs grep -nE 'bash +\"?\\\$\\{?(GH_SH|GIT_SH)' 2>/dev/null || true"
  [ -z "$output" ] || { printf 'bash "$GH_SH" style call(s):\n%s\n' "$output" >&2; false; }
}
