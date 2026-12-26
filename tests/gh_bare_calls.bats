#!/usr/bin/env bats
# reads-task-notes: scans the whole tree or a task note, so CI runs it on task-note PRs too (tests.yml notes-tests)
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

# T20261220-827854: _gh/fresh-base.sh fell back to the sibling `git.sh` after the forwarder was removed, and the
# `_gh/(gh|git).sh` grep above could not see a same-directory name. Two guards for that shape.

# _live_files — tracked files that may not carry a forwarder: _gh/go and tests/ keep the name as a program name in
# messages and as stub files, dev/ is the record.
_live_files() { git -C "$REPO_ROOT" ls-files | grep -vE '^(dev/|tests/|_gh/go/)'; }

@test "no live file names a bare gh.sh or git.sh forwarder (a sibling path, a default or a comment)" {
  cd "$REPO_ROOT"
  run bash -c "$(declare -f _live_files); REPO_ROOT='$REPO_ROOT'; _live_files | xargs grep -nE '(^|[^A-Za-z0-9_.-])(gh|git)\.sh([^A-Za-z0-9_-]|\$)' || true"
  [ -z "$output" ] || { printf 'reference(s) to a gh.sh / git.sh forwarder:\n%s\n' "$output" >&2; false; }
}

@test "a gh or git command variable defaults to nothing or to the bare command" {
  cd "$REPO_ROOT"
  # ${GH_SH:-gh}, ${LAND_GIT:-git}, ${FRESH_BASE_GIT:-git}: any other default (a script path) is a stale forwarder;
  # the ccxp-gh link (migrate/migrations/7.17.0) is the one named binary allowed.
  run bash -c "$(declare -f _live_files); REPO_ROOT='$REPO_ROOT'; _live_files | xargs grep -noE '\\\$\{[A-Z0-9_]*(GH|GIT)(_SH|_BIN)?:-[^}]*\}' | grep -vE ':-(gh|git)?\}\$' | grep -E '\{([A-Z0-9_]*_)?(GH|GIT)(_SH|_BIN)?:-' | grep -v 'ccxp-gh' || true"
  [ -z "$output" ] || { printf 'gh/git variable default is not bare:\n%s\n' "$output" >&2; false; }
}
