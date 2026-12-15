#!/usr/bin/env bash
# _gh/gh.sh — minimal forwarder to the compiled account-picking binary
# (T20261020-231370, stage 2). Drop-in for `gh`:
#
#   bash gh.sh pr list --state merged
#   bash gh.sh api repos/OWNER/REPO --jq .default_branch
#
# All picker logic (which authenticated gh account has access to the repo at
# $PWD's `origin`, write access preferred; account cache; self-heal on
# permission errors) lives in the Go binary `ccxp-gh`, built and installed by
# `_gh/go/install.sh` (default ~/.local/bin/ccxp-gh; override with
# CCXP_GH_BIN). Read from `gh auth status --json hosts`, never prose.
#
# By absolute path, not PATH: ~/.local/bin is only on PATH in login shells,
# so non-login shells (bats, the Claude tool shell) would otherwise miss it.
#
# No binary installed (e.g. a GitHub Actions runner): plain `gh`, which uses
# the runner's single GH_TOKEN — no account ambiguity there. Callers migrate
# to bare `gh`/`git` in a follow-up, after which this forwarder is deleted.
set -uo pipefail

function forward-gh() {
  local bin="${CCXP_GH_BIN:-${HOME:-/nonexistent}/.local/bin/ccxp-gh}"
  if [[ -f "$bin" && -x "$bin" ]]; then
    exec "$bin" gh "$@"
  fi
  [[ "${CCXP_GH_DEBUG:-0}" == "1" ]] && printf 'ccxp-gh forwarder: no binary at %s; running plain gh (no account switching)\n' "$bin" >&2
  exec gh "$@"
}

# Run only if executed directly (not sourced).
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  forward-gh "$@"
fi
