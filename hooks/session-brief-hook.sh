#!/usr/bin/env bash
# PROTOTYPE, not wired into hooks.json (spike T20261207-299714; result in dev/docs/2026-12-11-hooks-vs-persona-spike.md).
# SessionStart hook: do the session-start "Repo freshness" fetch and the "Slack alerts check" due test in a script and
# hand the facts to the model as additionalContext, so the persona need only say what to do with them.
# Facts, not commands: the alerts section says only that a read is due; the consent and read-only rules stay in the persona.
# Silent (no output, exit 0) when nothing applies or anything fails.
set -uo pipefail

function session-brief-hook() {
  command -v jq >/dev/null 2>&1 || return 0
  local here json cwd repo lines=() out tmo=()
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  json=$(cat 2>/dev/null) || json=''
  cwd=$(jq -r '.cwd // empty' <<<"$json" 2>/dev/null) || cwd=''
  repo="${cwd:-$PWD}"
  if git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 && git -C "$repo" remote get-url origin >/dev/null 2>&1; then
    # stock macOS has no timeout; use gtimeout, else fetch without one (the hook timeout still bounds it)
    if command -v timeout >/dev/null 2>&1; then tmo=(timeout 15); elif command -v gtimeout >/dev/null 2>&1; then tmo=(gtimeout 15); fi
    if GIT_TERMINAL_PROMPT=0 "${tmo[@]}" git -C "$repo" -c gc.auto=0 fetch --quiet --no-tags --no-prune --no-recurse-submodules origin >/dev/null 2>&1; then
      lines+=("Repo freshness: origin of $repo was fetched at session start; read repo state from origin refs, the working tree is the owner's and untouched.")
    else
      lines+=("Repo freshness: the session-start fetch of $repo failed; answers about repo state may come from stale origin refs.")
    fi
  fi
  if out=$(bash "$here/../agent-pairing/scripts/alerts-due.sh" check 2>/dev/null) && [[ -n "$out" ]]; then
    lines+=("Slack alerts check: due now, read window start ${out}. Follow agent-pairing/alerts.md.")
  fi
  [[ ${#lines[@]} -gt 0 ]] || return 0
  jq -cn --arg c "$(printf '%s\n' "${lines[@]}")" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  session-brief-hook "$@" || true
  exit 0
fi
