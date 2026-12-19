#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Refuses a tool call that tries to make a bus note look owner-typed
# (T20261219-132548): the owner-send subcommand, an origin flag or env var, or a direct write into the bus folder.
# Only the UserPromptSubmit hook (`bus.sh owner-send`) may write origin "owner"; the model's own `bus.sh send` is always "agent".
# Covers Bash tool calls that name the bus (a heredoc body is read as data unless it feeds a shell or interpreter; a deliberately mismatched <<WORD can still hide lines) (the Write and Edit tools are not covered). Limit: a text match on the command line stops accidents and injected instructions inside one OS user, not a determined
# local attacker (no signing key; spec: dev/docs/cross-account-bus-spec.md).
# - Deny is a JSON permissionDecision "deny" on stdout (exit 0), like rm-guard.sh. Fails OPEN without jq.
set -uo pipefail

function bus-origin-guard() {
  local json cmd why="" lc
  json="$(cat)"
  command -v jq >/dev/null 2>&1 || return 0
  cmd="$(jq -r '.tool_input.command // empty' <<<"$json" 2>/dev/null)" || return 0
  [[ -n "$cmd" ]] || return 0
  # heredoc bodies (the lines up to the terminator) are data such as note text; every command line stays, including text after "<<WORD"
  lc="$(printf '%s\n' "$cmd" | awk '
    term != "" { l = $0; sub(/^\t+/, "", l); if (l == term) term = ""; next }
    { print }
    match($0, /(^|[^<])<<-?[ \t]*["\047]?[A-Za-z_][A-Za-z0-9_]*/) {
      w = substr($0, RSTART, RLENGTH); sub(/^.*<<-?[ \t]*["\047]?/, "", w); term = w }' | tr '[:upper:]' '[:lower:]')"
  # ...unless the command runs a shell or interpreter other than bus.sh itself: a heredoc body may then be the program (piped to bash, written to a script and run)
  if [[ "$(sed -E 's/(bash|sh|zsh)[[:space:]]+[^[:space:]]*bus\.sh//g' <<<"$cmd")" =~ (^|[^a-zA-Z0-9_./-])(bash|sh|zsh|dash|python3?|perl|ruby|node|eval|source)([^a-zA-Z0-9_./-]|$) ]]; then
    lc="$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')"
  fi
  # only a command that touches the bus at all is examined: a commit message or branch name that says "owner-send" is not an attempt
  [[ "$lc" =~ (bus\.sh|bus_cmd|bus_main|bus_origin|\.ccxp/bus|ccxp_bus_root) ]] || return 0
  if [[ "$lc" =~ owner[-_]send ]]; then why="the owner-send path"
  elif [[ "$lc" =~ bus_origin ]]; then why="BUS_ORIGIN"
  elif [[ "$lc" =~ --origin ]]; then why="an --origin flag"
  elif [[ "$lc" =~ origin[^a-z0-9]{0,8}owner ]]; then why="origin owner"
  elif [[ "$lc" =~ (\.ccxp/bus|ccxp_bus_root) && "$lc" =~ (inbox|archive) \
      && "$(sed -E 's#[0-9]*>&[0-9-]*##g; s#[0-9]*>[[:space:]]*/dev/null##g' <<<"$lc")" =~ (\>|(^|[^a-z0-9_])(tee|sed|cp|mv|dd|ln|install|perl|python3?|ruby|node|truncate|awk)([^a-z0-9_]|$)) ]]; then why="a write into the bus folder"
  fi
  [[ -n "$why" ]] || return 0
  jq -cn --arg w "$why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
    permissionDecisionReason: ("bus-origin-guard: refused (" + $w + "). A bus note is marked owner only when the owner typed /bus send or /bus reply themselves (the prompt hook writes it). Notes you send are always marked agent: use plain `bus.sh send`; never set or fake an origin.")}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  bus-origin-guard "$@"
fi
