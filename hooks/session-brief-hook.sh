#!/usr/bin/env bash
# SessionStart hook (startup|resume), T20261211-203779 (spike T20261207-299714, dev/docs/2026-12-11-hooks-vs-persona-spike.md).
# Does the session-start work the ccxp-agent persona used to spell out and hands the model the FACTS as additionalContext:
#   alerts      the Slack alerts due test (`alerts-due.sh check --peek`, read-only, so it does not consume the rate-limit
#               window). Only when the profile uses the persona (settings.json .agent == ccxp-agent). Fact only: the consent
#               and read-only rules stay in the persona and agent-pairing/alerts.md.
#   freshness   one `git fetch origin` of the cwd repo and of the session's active repo (`_repos/active.sh resolve`), one shared
#               12 s deadline; writes only inside .git, never touches a working tree. Safe for every plugin user.
#   autosync    (also run at the end of `freshness`, so it never races that fetch) on by default (CCXP_AUTO_SYNC=0 turns it off; any other value or unset is on): `repo/scripts/session-sync.sh start <cwd repo>`,
#               a fast-forward of a clean clone on its default branch (never a linked worktree), bounded by a 7 s deadline; a line only on skip or failure.
#               The same sync runs again during the session (`session-sync.sh hook`, UserPromptSubmit, T20261222-179589).
#   all         alerts and freshness (default; tests; autosync is never part of it). hooks.json runs the two modes as separate entries so a slow fetch cannot lose the alerts line.
# Silent (no output, exit 0) when nothing applies or anything fails. Bash 3.2 safe (stock macOS).
set -uo pipefail

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh"

function sb-persona-on() {
  local dir="${CCXP_PROFILE_DIR:-}"
  [ -n "$dir" ] || return 1
  [ "$(jq -r '.agent // empty' "$dir/settings.json" 2>/dev/null)" = ccxp-agent ]
}

function sb-alerts() {
  local here out
  sb-persona-on || return 0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if out=$(bash "$here/../agent-pairing/scripts/alerts-due.sh" check --peek 2>/dev/null) && [[ -n "$out" ]]; then
    echo "Slack alerts check: a read is due now, window start ${out}."
  fi
}

# sb-fetch <repo> <deadline-epoch>: prints one fact line, or nothing when it is not a repo with an origin or the deadline passed
function sb-fetch() {
  local repo="$1" deadline="$2" left tool=""
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 && git -C "$repo" remote get-url origin >/dev/null 2>&1 || return 0
  left=$((deadline - $(date +%s)))
  ((left > 0)) || return 0
  # stock macOS has no timeout; use gtimeout, else fetch without one (the hook timeout still bounds it)
  if command -v timeout >/dev/null 2>&1; then tool=timeout; elif command -v gtimeout >/dev/null 2>&1; then tool=gtimeout; fi
  if GIT_TERMINAL_PROMPT=0 ${tool:+"$tool" "$left"} git -C "$repo" -c gc.auto=0 fetch --quiet --no-tags --no-prune --no-recurse-submodules origin >/dev/null 2>&1; then
    echo "Repo freshness: origin of $repo was fetched at session start; read repo state from origin refs, the working tree is the owner's and untouched."
  else
    echo "Repo freshness: the session-start fetch of $repo failed; answers about repo state may come from stale origin refs."
  fi
}

function sb-freshness() {
  local cwd="$1" here deadline act="" top
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  deadline=$(($(date +%s) + 12))
  sb-fetch "$cwd" "$deadline"
  if [ -r "$here/../_repos/active.sh" ]; then
    act=$(cd "$cwd" 2>/dev/null && bash "$here/../_repos/active.sh" resolve 2>/dev/null) || act=""
    if [ -n "$act" ] && [ -d "$act" ]; then
      top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null || true)
      [ "$(cd "$act" && pwd -P)" = "$(cd "${top:-$cwd}" 2>/dev/null && pwd -P)" ] || sb-fetch "$act" "$deadline"
    fi
  fi
}

# sb-autosync <cwd> <session>: fast-forward of the session's own repo, on unless CCXP_AUTO_SYNC is exactly 0; prints only a skip or failure line
function sb-autosync() {
  [[ "${CCXP_AUTO_SYNC:-}" == 0 ]] && return 0
  local here tool="" out
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if command -v timeout >/dev/null 2>&1; then tool=timeout; elif command -v gtimeout >/dev/null 2>&1; then tool=gtimeout; fi
  out=$(CCXP_SYNC_FETCH_TIMEOUT=6 ${tool:+"$tool" 7} bash "$here/../repo/scripts/session-sync.sh" start "$1" "${2:-}" 2>/dev/null) || true
  [[ -n "$out" ]] && echo "Repo sync (CCXP_AUTO_SYNC=0 turns it off): $out"
  return 0
}

function session-brief-hook() {
  command -v jq >/dev/null 2>&1 || return 0
  local mode="${1:-all}" json cwd sid lines="" a
  json=$(cat 2>/dev/null) || json=''
  cwd=$(jq -r '.cwd // empty' <<<"$json" 2>/dev/null) || cwd=''
  cwd="${cwd:-$PWD}"
  sid=$(jq -r '.session_id // empty' <<<"$json" 2>/dev/null) || sid=''
  case "$mode" in
    alerts|all) lines="$(sb-alerts)" ;;
  esac
  case "$mode" in
    freshness|all) lines="${lines:+$lines$'\n'}$(sb-freshness "$cwd")" ;;
  esac
  # autosync runs after the freshness fetch in the same process: two parallel hook entries could collide on the ref locks
  case "$mode" in
    freshness) a="$(sb-autosync "$cwd" "$sid")"; lines="${lines:+$lines${a:+$'\n'}}$a" ;;
  esac
  case "$mode" in
    autosync) lines="$(sb-autosync "$cwd" "$sid")" ;;
  esac
  [[ -n "${lines//[$'\n']/}" ]] || return 0
  jq -cn --arg c "$lines" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  session-brief-hook "$@" || true
  exit 0
fi
