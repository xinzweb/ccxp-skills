#!/usr/bin/env bash
# migrate/migrations/7.8.0-session-isolation.sh — migration unit: the profile ledger becomes one ledger per session
# (wraps `session.sh migrate-isolation`, T20261212-295227). Run as `bash <this file> <cmd>`; the contract is in
# migrate/SKILL.md. Reads only $CLAUDE_CONFIG_DIR / CCXP_* paths (d82), never a literal profile path.
#
#   title | detect | dry-run | questions | answer <key> <slot|skip> | apply | verify | rollback
#
# detect is due when the legacy ledger holds at least one row and the isolation flag is absent (data, not a version record).
# The unplaced rows are asked through questions/answer; <sessions>/migration-review.md stays the backing store.
set -uo pipefail

_MI_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_MI_ROOT="$(cd "$_MI_HERE/../.." && pwd)"
# shellcheck source=/dev/null
[ -r "$_MI_ROOT/_session/profile-dir.sh" ] && . "$_MI_ROOT/_session/profile-dir.sh"
_MI_SESSION="$_MI_ROOT/_session/session.sh"

function mi_paths() {
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  MI_LEDGER="${CCXP_LEDGER_FILE:-${CCXP_PROFILE_DIR%/}/ccxp-ledger.json}"
  MI_SD="${CCXP_SESSIONS_DIR:-${CCXP_PROFILE_DIR%/}/ccxp-sessions}"
  MI_FLAG="$MI_SD/.isolation"
  MI_REVIEW="$MI_SD/migration-review.md"
}

function mi_detect() {
  mi_paths || return 2
  command -v jq >/dev/null 2>&1 || return 2
  [[ -s "$MI_LEDGER" && ! -f "$MI_FLAG" ]] || return 1
  jq -e '((.running // []) + (.next // []) + (.parked // [])) | length > 0' "$MI_LEDGER" >/dev/null 2>&1
}

function mi_session() { bash "$_MI_SESSION" migrate-isolation "$@"; }

# questions: the unplaced rows with no answer yet, "key<TAB>prompt". Re-runs the (idempotent, answer-keeping) dry run first.
function mi_questions() {
  mi_paths || return 2
  [[ ! -f "$MI_FLAG" ]] || return 0
  mi_session --dry-run >/dev/null 2>&1 || return 1
  [[ -f "$MI_REVIEW" ]] || return 0
  local line key rest
  while IFS= read -r line; do
    if [[ "$line" =~ ^-\ \[([^]]+)\]\ (.*)[|][[:space:]]*slot:[[:space:]]*$ ]]; then
      key="${BASH_REMATCH[1]}"; rest="${BASH_REMATCH[2]}"
      rest="${rest//$'\t'/ }"
      printf '%s\t%s (answer a slot label such as a repo name, or skip)\n' "$key" "${rest% }"
    fi
  done < "$MI_REVIEW"
}

function mi_valid_answer() { local v; v="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"; [[ "$v" == skip ]] || [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }

function mi_answer() {
  local key="${1:-}" val="${2:-}" tmp
  mi_paths || return 2
  [[ -n "$key" && -n "$val" ]] || { echo "usage: answer <key> <slot|skip>" >&2; return 2; }
  mi_valid_answer "$val" || { echo "answer must be skip or a label of letters, digits, . _ -" >&2; return 2; }
  [[ -f "$MI_REVIEW" ]] || { echo "no review file; run dry-run first" >&2; return 2; }
  grep -qF -- "- [$key] " "$MI_REVIEW" || { echo "no such row: $key" >&2; return 2; }
  tmp="$MI_REVIEW.tmp$$"
  awk -v k="- [$key] " -v v="$val" 'index($0, k) == 1 { sub(/slot:[^|]*$/, "slot: " v) } { print }' "$MI_REVIEW" > "$tmp" \
    && chmod 600 "$tmp" 2>/dev/null && mv "$tmp" "$MI_REVIEW"
}

function mi_verify() {
  mi_paths || return 2
  [[ -f "$MI_FLAG" ]] || { echo "isolation flag missing: $MI_FLAG"; return 1; }
  [[ ! -e "$MI_LEDGER" ]] || { echo "legacy ledger still present: $MI_LEDGER"; return 1; }
  echo "isolation on; legacy ledger moved aside"
}

function mi_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    title) echo "session isolation" ;;
    detect) mi_detect ;;
    dry-run) mi_session --dry-run ;;
    questions) mi_questions ;;
    answer) mi_answer "$@" ;;
    apply) mi_session --apply ;;
    verify) mi_verify ;;
    rollback) mi_session --rollback ;;
    *) echo "usage: $(basename "$0") title|detect|dry-run|questions|answer <key> <slot|skip>|apply|verify|rollback" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  mi_main "$@"
  exit $?
fi
