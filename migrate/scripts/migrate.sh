#!/usr/bin/env bash
# migrate/scripts/migrate.sh — dispatcher for the /migrate skill (T20261212-373549).
#
#   migrate.sh detect                   due migrations, "<id><TAB><title>" per line; always exit 0, silent on failure
#   migrate.sh nudge                    SessionStart hook: one JSON systemMessage "N upgrade step(s) due (titles): run /migrate" when anything is due; read-only, silent otherwise
#   migrate.sh list                     every migration, "<id><TAB><due|ok><TAB><title>"
#   migrate.sh status                   list plus the last run-log line per id, then the four-line owner checklist (upgrades.md section 6)
#   migrate.sh dry-run|questions|apply|verify|rollback <id>     run one unit (logged except questions)
#   migrate.sh answer <id> <key> <value>                        answer one judgment item (logged without the value)
#
# A unit is migrate/migrations/<version>-<slug>.sh, run as `bash <unit> <cmd>` (contract: migrate/SKILL.md). <id> is its file
# name without .sh. Due = the unit's own `detect` exits 0 (derived from the data, never from a version or applied record).
# Run log: <profile>/ccxp-migrate.log (mode 600): "<utc>\t<id>\t<cmd>\t<exit>". No row data, no secrets.
# CCXP_MIGRATIONS_DIR overrides the unit directory (tests). Sourceable; bash 3.2 safe.
set -uo pipefail

_MG_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
[ -r "$_MG_HERE/../../_session/profile-dir.sh" ] && . "$_MG_HERE/../../_session/profile-dir.sh"

function mg_dir() { printf '%s' "${CCXP_MIGRATIONS_DIR:-$_MG_HERE/../migrations}"; }

# mg_ids: unit ids, oldest version first
function mg_ids() {
  local d f; d="$(mg_dir)"
  [[ -d "$d" ]] || return 0
  for f in "$d"/*.sh; do [[ -f "$f" ]] && basename "$f" .sh; done | sort -V
}

function mg_unit() { local f; f="$(mg_dir)/$1.sh"; [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && -f "$f" ]] || return 1; printf '%s' "$f"; }

function mg_title() { bash "$1" title 2>/dev/null | head -n 1; }

function mg_log() {
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 0
  local f="${CCXP_PROFILE_DIR%/}/ccxp-migrate.log"
  ( umask 077; printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3" >> "$f" ) 2>/dev/null
  chmod 600 "$f" 2>/dev/null
  return 0
}

function mg_due() { local id f; for id in $(mg_ids); do f="$(mg_unit "$id")" || continue; bash "$f" detect >/dev/null 2>&1 && printf '%s\t%s\n' "$id" "$(mg_title "$f")"; done; return 0; }

function mg_nudge() {
  command -v jq >/dev/null 2>&1 || return 0
  local due titles count noun msg
  due="$(mg_due)"
  [[ -n "$due" ]] || return 0
  titles="$(awk -F'\t' '{ printf "%s%s", (n++ ? ", " : ""), $2 }' <<<"$due")"
  count="$(grep -c . <<<"$due")"
  noun="steps"; [[ "$count" -eq 1 ]] && noun="step"
  msg="$count upgrade $noun due ($titles): run /migrate"
  jq -cn --arg m "$msg" '{systemMessage: $m, hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $m}}' 2>/dev/null
  return 0
}

function mg_list() {
  local id f st
  for id in $(mg_ids); do
    f="$(mg_unit "$id")" || continue
    if bash "$f" detect >/dev/null 2>&1; then st=due; else st=ok; fi
    printf '%s\t%s\t%s\n' "$id" "$st" "$(mg_title "$f")"
  done
}

function mg_status() {
  local id st title last log="${CCXP_PROFILE_DIR:-}/ccxp-migrate.log"
  while IFS=$'\t' read -r id st title; do
    [[ -n "$id" ]] || continue
    last=""
    [[ -f "$log" ]] && last="$(awk -F'\t' -v i="$id" '$2 == i { l = $1 " " $3 " exit " $4 } END { print l }' "$log")"
    printf '%s\t%s\t%s\tlast: %s\n' "$id" "$st" "$title" "${last:-never run}"
  done < <(mg_list)
  mg_checklist
}

# mg_checklist: the owner checklist after a plugin update (upgrades.md section 6); printed text only, writes nothing
function mg_checklist() {
  printf '\nAfter a plugin update:\n'
  printf '1. Update the plugin (/plugin).\n'
  printf '2. Reload or restart the session.\n'
  printf '3. Run /migrate until every unit above shows ok (data and install steps alike).\n'
  printf '4. Read the release notes: Deprecated, Removed, Migrations due, Owner steps after updating.\n'
}

function mg_run() {
  local cmd="$1" id="${2:-}" f rc; shift 2 2>/dev/null || shift $#
  [[ -n "$id" ]] || { echo "usage: migrate.sh $cmd <id>" >&2; return 2; }
  f="$(mg_unit "$id")" || { echo "migrate: no such migration: $id" >&2; return 2; }
  bash "$f" "$cmd" "$@"; rc=$?
  [[ "$cmd" == questions ]] || mg_log "$id" "$cmd" "$rc"
  return "$rc"
}

function migrate_main() {
  local cmd="${1:-}"
  case "$cmd" in
    detect) mg_due; return 0 ;;
    nudge) mg_nudge; return 0 ;;
    list) mg_list ;;
    status) mg_status ;;
    dry-run|questions|apply|verify|rollback) shift; mg_run "$cmd" "$@" ;;
    answer) shift; local id="${1:-}" f rc
      [[ -n "$id" ]] || { echo "usage: migrate.sh answer <id> <key> <value>" >&2; return 2; }
      f="$(mg_unit "$id")" || { echo "migrate: no such migration: $id" >&2; return 2; }
      shift; bash "$f" answer "$@"; rc=$?; mg_log "$id" "answer" "$rc"; return "$rc" ;;
    *) echo "usage: migrate.sh detect|nudge|list|status|dry-run|questions|apply|verify|rollback <id>|answer <id> <key> <value>" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  migrate_main "$@"
  exit $?
fi
