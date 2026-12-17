#!/usr/bin/env bash
# migrate/migrations/9.0.0-hud-fillcolor-retire.sh — migration unit: the HUD's retired `fillColor` key (T20261216-906176) and
# the older retired `fill` key are removed from `ccxp-hud.json`, in the user file and in every registered repo's project file.
# Run as `bash <this file> <cmd>`; the contract is in migrate/SKILL.md. Reads only $CLAUDE_CONFIG_DIR / CCXP_* paths, never a
# literal profile path.
#
#   title | detect | dry-run | questions | answer | apply | verify | rollback
#
# Files looked at (a file that is missing, unreadable, not valid JSON or not a JSON object is never due and never touched):
#   - <profile>/ccxp-hud.json (the user file, the same place hud/config.ts reads);
#   - <repo>/.claude/ccxp-hud.json for each repo in the registry ($CCXP_REPOS_FILE or <profile>/ccxp-repos.json, optional).
# Rules:
#   - a file that holds more than one JSON document counts as not valid and is left alone;
#   - the HUD already ignores both keys, so this only tidies old files: nothing about the look changes, no judgment item;
#   - apply backs each file up first as <file>.before-fillcolor-retire-<utc>, then removes only `fillColor` and `fill` (other
#     keys keep their values and order; jq writes two-space indent, the same shape `/hud config` writes);
#   - the backups are listed in <profile>/ccxp-hud-fillcolor-retire.tsv ("<file><TAB><backup>"), so rollback finds them even
#     when a repo left the registry;
#   - apply is idempotent: a file without the keys is skipped, so a re-run changes nothing and makes no new backup;
#   - rollback puts each backup back; the file it replaces is set aside as <file>.rolled-back-<utc>; nothing is deleted.
# detect is read from the data (a file that still has a key), never from a version or an applied record.
set -uo pipefail

_HF_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_HF_ROOT="$(cd "$_HF_HERE/../.." && pwd)"
# shellcheck source=/dev/null
[ -r "$_HF_ROOT/_session/profile-dir.sh" ] && . "$_HF_ROOT/_session/profile-dir.sh"

HF_KEYS='["fillColor","fill"]'

function hf_paths() {
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  HF_USER="${CCXP_PROFILE_DIR%/}/ccxp-hud.json"
  HF_REGISTRY="${CCXP_REPOS_FILE:-${CCXP_PROFILE_DIR%/}/ccxp-repos.json}"
  HF_MANIFEST="${CCXP_PROFILE_DIR%/}/ccxp-hud-fillcolor-retire.tsv"
}

# hf_files: the HUD config files that exist, one per line, the user file first, no duplicates
function hf_files() {
  local p f
  hf_paths || return 0
  {
    printf '%s\n' "$HF_USER"
    if [[ -f "$HF_REGISTRY" ]]; then
      while IFS= read -r p; do
        [[ -n "$p" ]] && printf '%s\n' "${p%/}/.claude/ccxp-hud.json"
      done < <(jq -r '.repos[]?.path // empty' "$HF_REGISTRY" 2>/dev/null)
    fi
  } | while IFS= read -r f; do
    [[ -f "$f" ]] && printf '%s\n' "$f"
  done | awk '!s[$0]++'
}

# hf_keys <file>: the retired keys the file still has, space separated (empty: none, or not a JSON object)
function hf_keys() {
  jq -rs --argjson k "$HF_KEYS" 'if length == 1 and (.[0] | type) == "object" then .[0] as $o | [$k[] as $x | select($o | has($x)) | $x] | join(" ") else "" end' "$1" 2>/dev/null
}

# hf_each_due <callback>: calls <callback> <file> <keys> for every file that still has a retired key
function hf_each_due() {
  local cb="$1" f k rc=0
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    k="$(hf_keys "$f")"
    [[ -n "$k" ]] || continue
    "$cb" "$f" "$k" || rc=1
  done < <(hf_files)
  return "$rc"
}

function hf_detect() {
  hf_paths || return 2
  local f
  while IFS= read -r f; do
    [[ -n "$f" && -n "$(hf_keys "$f")" ]] && return 0
  done < <(hf_files)
  return 1
}

# hf_unique <path>: <path>, or <path>-1, <path>-2 ... the first that does not exist (nothing is ever overwritten)
function hf_unique() {
  local base="$1" cand="$1" k=0
  while [[ -e "$cand" || -L "$cand" ]]; do k=$((k + 1)); cand="$base-$k"; done
  printf '%s' "$cand"
}

function hf_dry_file() { echo "  $1: would remove $2"; }

function hf_dry_run() {
  hf_paths || { echo "no profile directory or no jq; nothing to migrate"; return 0; }
  local n=0 f k
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    k="$(hf_keys "$f")"; [[ -n "$k" ]] || continue
    hf_dry_file "$f" "$k"; n=$((n + 1))
  done < <(hf_files)
  echo "$n file(s) to change; each is backed up first, next to it, as <file>.before-fillcolor-retire-<utc> (do not commit the backups); nothing else in them changes"
}

function hf_apply_file() {
  local f="$1" k="$2" b tmp
  tmp="$f.tmp.$$"
  # nothing is created next to a file that cannot be rewritten: check and build the new content first
  [[ -w "$f" ]] || { echo "not writable, file untouched: $f" >&2; return 1; }
  if ! jq --argjson k "$HF_KEYS" 'del(.[$k[]])' "$f" > "$tmp" 2>/dev/null || ! jq -e 'type == "object"' "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"; echo "could not rewrite, file untouched: $f" >&2; return 1
  fi
  b="$(hf_unique "$f.before-fillcolor-retire-$HF_TS")"
  if ! cp -p "$f" "$b"; then rm -f "$tmp"; echo "backup failed, file untouched: $f" >&2; return 1; fi
  # record the backup before the file is touched, so rollback always finds it
  if ! { ( umask 077; printf '%s\t%s\n' "$f" "$b" >> "$HF_MANIFEST" ) && chmod 600 "$HF_MANIFEST" 2>/dev/null; }; then
    rm -f "$tmp"; echo "could not record the backup in $HF_MANIFEST, file untouched (backup: $b): $f" >&2; return 1
  fi
  # write through the path so a symlinked file, its mode and its owner stay as they are
  if ! cat "$tmp" > "$f"; then rm -f "$tmp"; echo "write failed, restore from $b: $f" >&2; return 1; fi
  rm -f "$tmp"
  echo "removed $k from $f (backup: $b)"
}

function hf_apply() {
  hf_paths || return 0
  HF_TS="$(date -u +%Y%m%dT%H%M%SZ)"
  hf_each_due hf_apply_file
}

function hf_verify() {
  hf_paths || return 2
  local f k bad=0
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    k="$(hf_keys "$f")"
    [[ -z "$k" ]] || { echo "still has $k: $f"; bad=1; }
  done < <(hf_files)
  (( bad == 0 )) && echo "no HUD config file has fillColor or fill"
  return "$bad"
}

function hf_rollback() {
  hf_paths || return 2
  [[ -f "$HF_MANIFEST" ]] || { echo "nothing to roll back (no backups recorded)"; return 0; }
  local ts f b aside n=0 rc=0 left
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  left="$(mktemp "${HF_MANIFEST}.XXXXXX")" || return 1
  while IFS=$'\t' read -r f b; do
    [[ -n "$f" && -n "$b" ]] || continue
    if [[ ! -f "$b" ]]; then echo "backup is gone, skipped: $b" >&2; continue; fi
    aside="$(hf_unique "$f.rolled-back-$ts")"
    if [[ -e "$f" ]]; then
      cp -p "$f" "$aside" || { echo "could not set aside $f" >&2; printf '%s\t%s\n' "$f" "$b" >> "$left"; rc=1; continue; }
    fi
    # write through the path (a symlinked file stays a link); a missing file is recreated
    if { [[ -e "$f" ]] && cat "$b" > "$f"; } || { [[ ! -e "$f" ]] && cp -p "$b" "$f"; }; then
      mv "$b" "$(hf_unique "$b.restored-$ts")"
      echo "restored $f (the file it replaced is $aside)"; n=$((n + 1))
    else
      printf '%s\t%s\n' "$f" "$b" >> "$left"; echo "restore failed: $f (current content kept in $aside)" >&2; rc=1
    fi
  done < "$HF_MANIFEST"
  if [[ -s "$left" ]]; then mv "$left" "$HF_MANIFEST"; else rm -f "$left"; mv "$HF_MANIFEST" "$(hf_unique "$HF_MANIFEST.rolled-back-$ts")"; fi
  echo "rolled back $n file(s); backups kept as <backup>.restored-$ts, nothing deleted"
  return "$rc"
}

function hf_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    title) echo "HUD config: drop the retired fillColor and fill keys" ;;
    detect) hf_detect ;;
    dry-run) hf_dry_run ;;
    questions) return 0 ;;
    answer) echo "no open questions" >&2; return 2 ;;
    apply) hf_apply ;;
    verify) hf_verify ;;
    rollback) hf_rollback ;;
    *) echo "usage: $(basename "$0") title|detect|dry-run|questions|answer|apply|verify|rollback" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  hf_main "$@"
  exit $?
fi
