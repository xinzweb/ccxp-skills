#!/usr/bin/env bats
# Tests for _session/_lib.sh's _session_gh(): calls bare `gh`, passing
# GH_TOKEN only when a session token (SESSION_TOKEN / PROJECT_PAT) is set
# (T20261215-624512 removed the sibling wrapper lookup).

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

@test "_session_gh: a call the board token is refused is made again as gh's own account (T20261231-936709)" {
  gh() { [ "${GH_TOKEN:-}" != board-only ] || { echo refusal-body; return 1; }; echo "as=${GH_TOKEN:-own} $*"; }
  # whichever variable holds the board token, GH_TOKEN included, exported or not
  for var in SESSION_TOKEN PROJECT_PAT GH_TOKEN; do
    unset SESSION_TOKEN PROJECT_PAT GH_TOKEN
    printf -v "$var" board-only
    [ "$(_session_gh pr view 1)" = "as=own pr view 1" ] || { echo "failed for $var"; return 1; }
    export "$var"
    [ "$(_session_gh api graphql -f query=mutation)" = "as=own api graphql -f query=mutation" ] || { echo "failed for exported $var"; return 1; }
    export -n "$var"
  done
}

@test "_session_gh: a GH_TOKEN beside a refused board token is kept (T20261231-936709)" {
  # no stored login here: GH_TOKEN is the only other way in (an Actions runner)
  gh() { [ "${GH_TOKEN:-}" = good-gh ] || return 1; echo "as=$GH_TOKEN $*"; }
  export GH_TOKEN=good-gh
  [ "$(PROJECT_PAT=board-only _session_gh pr view 1)" = "as=good-gh pr view 1" ]
  [ "$(SESSION_TOKEN=board-only _session_gh pr view 1)" = "as=good-gh pr view 1" ]
}

@test "_session_gh: when gh's own account fails too, the call fails (T20261231-936709)" {
  gh() { echo "no-${GH_TOKEN:-own}"; return 4; }
  SESSION_TOKEN=board-only
  run _session_gh pr view 1
  [ "$status" -eq 4 ]
  [ "$output" = "no-own" ]
}

