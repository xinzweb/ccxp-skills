#!/usr/bin/env bash
# gh-config.sh — which GitHub config dir (GH_CONFIG_DIR) would a shell started in a folder have?
# The one home of the rule (dev/guidelines.md Multi-repo), sourced by the HUD (hud/scripts/hud-lib.sh) and by
# agent-pairing/scripts/repo-account.sh (the soft switch gate, T20261214-664125). Read-only, no network.
#
#   gh-config-envrc-lookup <dir>   `value <path>` | `none` | `unknown`
#       direnv loads the NEAREST .envrc, which may chain to a parent with source_up / source_up_if_exists.
#       Understands `export GH_CONFIG_DIR=<path>` with ~, $HOME, ${HOME} and quotes; any other variable or
#       command substitution is `unknown`, and so is an .envrc that mentions GH_CONFIG_DIR, source_env, source_url, dotenv, eval, source or `. file` in a way
#       the parse cannot read (fail closed for the soft switch gate); no assignment in the chain is `none`.
#   gh-config-dir-from-envrc <dir> the `value` path, or nothing
#   gh-config-dir <dir>            direnv's answer (2 s timeout, local) when direnv exists, else the .envrc parse, else nothing
#
# Known limits: a value is taken from the last assignment line of the nearest .envrc that assigns it (a later override in the same
# file or in a parent after source_up is not followed); GH_TOKEN / GITHUB_TOKEN are not looked at. Both are on the safe side for
# the owner's setups and noted in repo/SKILL.md.
#
# Sourceable (functions only), bash 3.2 safe.

function gh-config-run-timeout() {
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"; return; fi
  if command -v gtimeout >/dev/null 2>&1; then gtimeout "$secs" "$@"; return; fi
  local pid watcher rc=0
  "$@" & pid=$!
  # The watchdog must not hold the caller's stdout open (a $(...) would wait for it).
  ( sleep "$secs"; kill "$pid" 2>/dev/null ) >/dev/null 2>&1 &
  watcher=$!
  wait "$pid" 2>/dev/null || rc=$?
  kill "$watcher" 2>/dev/null || true
  return "$rc"
}

function gh-config-envrc-lookup() {
  local dir="$1" f line val
  while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "." ]; do
    f="$dir/.envrc"
    if [ -r "$f" ]; then
      line=$(grep -E '^[[:space:]]*(export[[:space:]]+)?GH_CONFIG_DIR=' "$f" 2>/dev/null | tail -n 1) || line=""
      if [ -n "$line" ]; then
        val="${line#*GH_CONFIG_DIR=}"
        val="${val%%[[:space:]]#*}"
        val="${val%\"}"; val="${val#\"}"; val="${val%\'}"; val="${val#\'}"
        val="${val//\$\{HOME\}/$HOME}"; val="${val//\$HOME/$HOME}"
        if [ "${val:0:1}" = "~" ] && { [ "${#val}" -eq 1 ] || [ "${val:1:1}" = "/" ]; }; then val="$HOME${val:1}"; fi
        case "$val" in *'$'*|*'`'*|'') printf 'unknown\n'; return 0 ;; esac
        printf 'value %s\n' "$val"
        return 0
      fi
      # An assignment the strict parse above cannot see (`export A=1 GH_CONFIG_DIR=x`, `source_env`, `source_url`, `dotenv`, `eval`, `source`, `. file`)
      # must not read as "no assignment": the soft switch gate would fail open. Comments do not count.
      if grep -qE '^[^#]*(GH_CONFIG_DIR|source_env|source_url|dotenv|(^|[;&|[:space:]])(eval|source|\.)[[:space:]])' "$f" 2>/dev/null; then printf 'unknown\n'; return 0; fi
      grep -qE '^[[:space:]]*source_up(_if_exists)?([[:space:]]|$)' "$f" 2>/dev/null || { printf 'none\n'; return 0; }
    fi
    dir=$(dirname "$dir")
  done
  printf 'none\n'
}

function gh-config-dir-from-envrc() {
  local r; r=$(gh-config-envrc-lookup "$1")
  case "$r" in "value "*) printf '%s' "${r#value }" ;; esac
}

function gh-config-dir() {
  local root="$1" d=""
  if command -v direnv >/dev/null 2>&1; then
    # The launch directory's value must not leak into the answer.
    d=$( (unset GH_CONFIG_DIR; cd "$root" 2>/dev/null && gh-config-run-timeout 2 direnv exec "$root" printenv GH_CONFIG_DIR) 2>/dev/null ) || d=""
  fi
  [ -n "$d" ] || d=$(gh-config-dir-from-envrc "$root")
  printf '%s' "$d"
}
