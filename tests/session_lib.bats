#!/usr/bin/env bats
# Tests for _session/_lib.sh's _session_gh(): calls bare `gh`, passing
# GH_TOKEN only when a session token (SESSION_TOKEN / PROJECT_PAT) is set
# (T20261215-624512 removed the _gh/gh.sh wrapper lookup).

load test_helper
setup() {
  source "$REPO_ROOT/_session/_lib.sh"
  # Tests control token resolution explicitly — don't let ambient CI env
  # tokens (GH_TOKEN is commonly pre-set by Actions for gh-CLI auth) leak in.
  unset SESSION_TOKEN PROJECT_PAT GH_TOKEN
  stub_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$stub_bin"
  cat > "$stub_bin/gh" <<'STUB'
#!/usr/bin/env bash
printf 'plain-gh-invoked: %s token=%s\n' "$*" "${GH_TOKEN:-<unset>}"
STUB
  chmod +x "$stub_bin/gh"
  PATH="$stub_bin:$PATH"
}

@test "_session_gh runs bare gh with no token of its own when none is set" {
  [ "$(_session_gh pr view 1)" = "plain-gh-invoked: pr view 1 token=<unset>" ]
}

@test "_session_gh passes the session token as GH_TOKEN (GHA runner shape)" {
  SESSION_TOKEN="secret-tok"
  [ "$(_session_gh pr view 1)" = "plain-gh-invoked: pr view 1 token=secret-tok" ]
}

@test "_session_gh no longer looks for a _gh/gh.sh sibling" {
  run grep -c '_gh/gh.sh' "$REPO_ROOT/_session/_lib.sh"
  [ "$output" = "0" ]
}
