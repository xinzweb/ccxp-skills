#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash, and Write|Edit|MultiEdit|NotebookEdit for the file-edit tools). Refuses a tool call that tries to make a bus note look owner-typed
# (T20261219-132548): the owner-send subcommand, an origin flag or env var, or a direct write into the bus folder.
# Only the UserPromptSubmit hook (`bus.sh owner-send`) may write origin "owner"; the model's own `bus.sh send` is always "agent".
# Bash: covers tool calls that name the bus (a heredoc body is read as data unless it feeds a shell or interpreter; a deliberately mismatched <<WORD can still hide lines).
# Write, Edit, MultiEdit, NotebookEdit: denied when the target path resolves (~, relative, `..`, symlinks) inside the bus folder (CCXP_BUS_ROOT, default ~/.ccxp/bus); any other path is allowed. Read-only tools are not wired. Limit: a text match on the command line stops accidents and injected instructions inside one OS user, not a determined
# local attacker (no signing key; spec: dev/docs/cross-account-bus-spec.md).
# - Deny is a JSON permissionDecision "deny" on stdout (exit 0), like rm-guard.sh. Fails OPEN without jq.
set -uo pipefail

# bus-phys-path <path> [<cwd>]: the physical absolute path (~ expanded, `..` and symlinks followed component by component, the tail may not exist yet)
function bus-phys-path() {
  local p="$1" cur="${2:-/}" comp rest link hops=0
  [[ "$p" == "~" || "$p" == "~/"* ]] && p="${HOME:-}${p#\~}"
  [[ "$p" == /* ]] && cur="/"
  [[ -d "$cur" ]] && cur="$(cd -P "$cur" 2>/dev/null && pwd -P)" || cur="/"
  rest="$p"
  while [[ -n "$rest" ]]; do
    comp="${rest%%/*}"
    if [[ "$rest" == */* ]]; then rest="${rest#*/}"; else rest=""; fi
    case "$comp" in
      ""|".") continue ;;
      "..") cur="$(dirname "$cur")"; continue ;;
    esac
    if [[ -L "$cur/$comp" ]]; then
      (( ++hops > 40 )) && { printf '%s' "$cur/$comp"; return 0; }
      link="$(readlink "$cur/$comp")"
      if [[ "$link" == /* ]]; then cur="/"; fi
      rest="$link${rest:+/$rest}"
    else
      cur="${cur%/}/$comp"
    fi
  done
  printf '%s' "$cur"
}

function bus-file-tool-guard() {
  local json="$1" tool path cwd root rp rr why
  tool="$(jq -r '.tool_name // empty' <<<"$json" 2>/dev/null)" || return 0
  case "$tool" in Write|Edit|MultiEdit|NotebookEdit) ;; *) return 1 ;; esac
  path="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // .tool_input.path // empty' <<<"$json" 2>/dev/null)" || return 0
  [[ -n "$path" ]] || return 0
  cwd="$(jq -r '.cwd // empty' <<<"$json" 2>/dev/null)"; [[ -n "$cwd" ]] || cwd="$PWD"
  root="${CCXP_BUS_ROOT:-${HOME:-}/.ccxp/bus}"
  rp="$(bus-phys-path "$path" "$cwd")"; rr="$(bus-phys-path "$root" "$PWD")"
  rr="${rr%/}"
  # case-folded: macOS volumes are usually case-insensitive, so ~/.CCXP/BUS is the same folder (a false deny on a case-only collision is harmless)
  rp="$(printf '%s' "$rp" | tr '[:upper:]' '[:lower:]')"; rr="$(printf '%s' "$rr" | tr '[:upper:]' '[:lower:]')"
  if [[ -n "$rr" && ( "$rp" == "$rr" || "$rp" == "$rr/"* ) ]]; then
    jq -cn --arg t "$tool" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
      permissionDecisionReason: ("bus-origin-guard: refused (" + $t + " into the bus folder). Bus notes are written only by bus.sh send (always origin agent) or by the owner-typed /bus hook; never edit the bus folder directly.")}}'
  fi
  return 0
}

function bus-origin-guard() {
  local json cmd why="" lc
  json="$(cat)"
  command -v jq >/dev/null 2>&1 || return 0
  bus-file-tool-guard "$json" && return 0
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
