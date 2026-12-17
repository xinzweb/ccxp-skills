#!/usr/bin/env bash
# pick-model.sh: print the model (haiku|sonnet|opus; fable only when chosen) a ccxp-agent job or autopilot cycle should run on.
# Read-only, no network, no writes. Contract and defaults: agent-pairing/model-picking.md.
#
#   pick-model.sh <kind> [--owner <model>] [--task-file <path>] [--estimation N] [--type T] [--explain]
#
# kind: lookup | status-probe | docs | record-answers | code | review | research | design | debug | rca | autopilot
# Precedence, first hit wins:
#   1. --owner <model>   the owner named a model in this request
#   2. an active global decision whose text is "model-pick: <kind|all>=<model>" (optional "[T1] " prefix; newest first; a kind match beats "all")
#   3. "modelPick" in <profile dir>/ccxp-hud.json: {"<kind|all>": "<model>"}
#   4. the built-in table (autopilot: from estimation/type, never haiku)
# An invalid value in 2 or 3 falls through to the next source. A bad kind or a bad --owner is exit 2.
# --explain prints "<model> <source>: <detail>" instead of the bare model.
# Decisions are read with hud/scripts/ledger.sh (store: CCXP_DECISIONS_FILE, else the ledger dir); global scope only.
set -euo pipefail

[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"

PM_KINDS="lookup status-probe docs record-answers code review research design debug rca autopilot"

function pm-valid-model() { case "${1:-}" in haiku | sonnet | opus | fable) return 0 ;; *) return 1 ;; esac; }

function pm-valid-kind() { local k; for k in $PM_KINDS; do [ "$k" = "${1:-}" ] && return 0; done; return 1; }

function pm-table() {
  case "$1" in
    lookup | status-probe) echo haiku ;;
    docs | record-answers | code | review) echo sonnet ;;
    research | design | debug | rca) echo opus ;;
  esac
}

# pm-frontmatter <file> <key>: the first-block frontmatter value, empty when absent or unreadable.
function pm-frontmatter() {
  [ -r "$1" ] || return 0
  awk -v k="$2" 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit }
    index($0, k ":") == 1 { sub(/^[^:]*:[ \t]*/, ""); sub(/[ \t]+#.*$/, ""); sub(/[ \t]+$/, ""); print; exit }' "$1"
}

# pm-autopilot <estimation> <type>: opus for big or hard work, else sonnet.
function pm-autopilot() {
  local est="${1:-}" type="${2:-}"
  [[ "$est" =~ ^[0-9]+$ ]] || est=0
  if ((10#$est >= 5)); then echo "opus estimation>=5"; return; fi
  case "$type" in research | rca | spike) echo "opus type=$type"; return ;; esac
  if [ "$type" = bug ] && ((10#$est >= 3)); then echo "opus bug estimation>=3"; return; fi
  echo "sonnet default cycle"
}

# pm-from-decision <kind>: model of the newest active global "model-pick:" decision for <kind>, else for "all".
# Reads through `ledger.sh decision list --json` (newest first), so the store location rules stay in one place
# (CCXP_DECISIONS_FILE, the ledger dir); an optional tier prefix such as "[T1] " is allowed; repo-scoped decisions never apply.
function pm-from-decision() {
  local ledger; ledger="$(dirname "${BASH_SOURCE[0]}")/../../hud/scripts/ledger.sh"
  [ -r "$ledger" ] && command -v jq >/dev/null 2>&1 || return 0
  bash "$ledger" decision list --json 2>/dev/null | jq -r --arg k "$1" '
    def pick($key): [.[] | select(type == "object" and (.scope // "global") == "global" and (.text | type == "string"))
        | (.text | ascii_downcase | capture("^\\s*(\\[[^]]*\\]\\s*)?model-pick:\\s*(?<key>[a-z-]+)\\s*=\\s*(?<m>haiku|sonnet|opus|fable)\\s*$")? // empty)
        | select(.key == $key) | .m] | first // empty;
    if type == "array" then (pick($k) // pick("all") // empty) else empty end' 2>/dev/null || true
}

function pm-from-config() {
  local f="${CCXP_PROFILE_DIR:-}/ccxp-hud.json"
  [ -n "${CCXP_PROFILE_DIR:-}" ] && [ -r "$f" ] && command -v jq >/dev/null 2>&1 || return 0
  jq -r --arg k "$1" 'if type == "object" and (.modelPick | type == "object") then
      ((.modelPick[$k] // empty), (.modelPick.all // empty)) | strings | select(. == "haiku" or . == "sonnet" or . == "opus" or . == "fable") else empty end' "$f" 2>/dev/null | head -n 1 || true
}

function pick-model() {
  local kind="" owner="" owner_set=0 tfile="" est="" type="" explain=0 m detail
  while [ $# -gt 0 ]; do
    case "$1" in
      --owner) [ $# -ge 2 ] || { echo "pick-model: --owner needs a value" >&2; return 2; }; owner="$2"; owner_set=1; shift 2 ;;
      --task-file) [ $# -ge 2 ] || { echo "pick-model: --task-file needs a value" >&2; return 2; }; tfile="$2"; shift 2 ;;
      --estimation) [ $# -ge 2 ] || { echo "pick-model: --estimation needs a value" >&2; return 2; }; est="$2"; shift 2 ;;
      --type) [ $# -ge 2 ] || { echo "pick-model: --type needs a value" >&2; return 2; }; type="$2"; shift 2 ;;
      --explain) explain=1; shift ;;
      -*) echo "pick-model: unknown option $1" >&2; return 2 ;;
      *) [ -z "$kind" ] && kind="$1" || { echo "pick-model: extra argument $1" >&2; return 2; }; shift ;;
    esac
  done
  pm-valid-kind "$kind" || { echo "pick-model: kind must be one of: $PM_KINDS" >&2; return 2; }
  if [ "$owner_set" = 1 ]; then
    pm-valid-model "$owner" || { echo "pick-model: --owner must be haiku, sonnet, opus or fable" >&2; return 2; }
    m="$owner"; detail="owner"
  fi
  if [ -z "${m:-}" ]; then m="$(pm-from-decision "$kind")"; [ -n "$m" ] && detail="decision"; fi
  if [ -z "${m:-}" ]; then m="$(pm-from-config "$kind")"; [ -n "$m" ] && detail="config"; fi
  if [ -z "${m:-}" ]; then
    detail="table"
    if [ "$kind" = autopilot ]; then
      [ -n "$est" ] || est="$(pm-frontmatter "$tfile" estimation)"
      [ -n "$type" ] || type="$(pm-frontmatter "$tfile" type)"
      local r; r="$(pm-autopilot "$est" "$type")"
      m="${r%% *}"; detail="table: ${r#* }"
    else
      m="$(pm-table "$kind")"; detail="table: $kind"
    fi
  fi
  if [ "$explain" = 1 ]; then echo "$m ${detail}"; else echo "$m"; fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  pick-model "$@"
fi
