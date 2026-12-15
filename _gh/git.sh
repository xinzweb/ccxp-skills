#!/usr/bin/env bash
# _gh/git.sh — minimal forwarder to the compiled account-picking binary
# (T20261020-231370, stage 2). Drop-in for `git`:
#
#   bash git.sh push -u origin <branch>
#   bash git.sh fetch origin
#
# `ccxp-gh git` picks the gh account with access to this repo, wires the
# repo-local `credential.helper` + `url.insteadOf`, then execs git with
# GH_TOKEN in the environment only (never argv). See _gh/gh.sh for how the
# binary is found (CCXP_GH_BIN, default ~/.local/bin/ccxp-gh) and for the
# no-binary fallback (plain `git`, e.g. on a GitHub Actions runner).
set -uo pipefail

function forward-git() {
  local bin="${CCXP_GH_BIN:-${HOME:-/nonexistent}/.local/bin/ccxp-gh}"
  if [[ -f "$bin" && -x "$bin" ]]; then
    exec "$bin" git "$@"
  fi
  [[ "${CCXP_GH_DEBUG:-0}" == "1" ]] && printf 'ccxp-gh forwarder: no binary at %s; running plain git (no account switching)\n' "$bin" >&2
  exec git "$@"
}

# Run only if executed directly (not sourced).
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  forward-git "$@"
fi
