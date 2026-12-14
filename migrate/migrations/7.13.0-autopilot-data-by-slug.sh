#!/usr/bin/env bash
# migrate/migrations/7.13.0-autopilot-data-by-slug.sh — migration unit: the autopilot's state, config and history move from each
# clone's dev/.autopilot-* files to <profile>/ccxp-autopilot/<owner>--<repo>/{state.json,config.json,history.jsonl}
# (T20261214-220182; owner decision d100000034). Run as `bash <this file> <cmd>`; the contract is in migrate/SKILL.md. Reads
# only $CLAUDE_CONFIG_DIR / CCXP_* paths (d82), never a literal profile path.
#
#   title | detect | dry-run | questions | answer | apply | verify | rollback
#
# Rules (one data directory per repo slug, from the registered clones that still carry the old files):
#   - copy once: a destination file that already exists is never replaced;
#   - several clones of one slug: the newest state and the newest config win (mtime), the histories merge unique, sorted by ts;
#   - a state saying on or paused is copied as `off` (holds, cursors and lifetime counters are kept; a run, its slots, its
#     dispatch clone and its wake are not: the new autopilot starts its own run) and reported;
#   - a history file that already exists in the data directory is merged with the old ones (union, sorted), never replaced;
#   - the marker is written only when every step succeeded, so a failed run is still due;
#   - the old files are never touched, so `git status` of every clone is unchanged;
#   - <slug dir>/migrated.json marks the slug done: a re-run is a no-op, and `rollback` sets the copied files aside (renamed
#     *.rolled-back, nothing deleted) and removes the marker so the unit is due again.
# detect is read from the data (a registered clone with old files and no marker), never from a version or an applied record.
set -uo pipefail

_MA_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_MA_ROOT="$(cd "$_MA_HERE/../.." && pwd)"
# shellcheck source=/dev/null
[ -r "$_MA_ROOT/_session/profile-dir.sh" ] && . "$_MA_ROOT/_session/profile-dir.sh"
# shellcheck source=/dev/null
. "$_MA_ROOT/autopilot/scripts/ap-data.sh"

function ma_paths() {
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  MA_REGISTRY="${CCXP_REPOS_FILE:-${CCXP_PROFILE_DIR%/}/ccxp-repos.json}"
  [[ -f "$MA_REGISTRY" ]] || return 1
  command -v jq >/dev/null 2>&1 || return 1
}

function ma_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

# ma_clones: registered clone paths that carry at least one old file, one per line
function ma_clones() {
  local p
  ma_paths || return 0
  while IFS= read -r p; do
    [[ -n "$p" && -d "$p" ]] || continue
    if [[ -f "$p/dev/.autopilot-state.json" || -f "$p/dev/.autopilot-config.json" || -f "$p/dev/.autopilot-history.jsonl" ]]; then
      printf '%s\n' "$p"
    fi
  done < <(jq -r '.repos[]?.path' "$MA_REGISTRY" 2>/dev/null)
}

# ma_groups: "<data dir><TAB><clone path>" per clone, sorted by data dir (AUTOPILOT_DATA_DIR is ignored: this is the real layout)
function ma_groups() {
  local p d
  while IFS= read -r p; do
    d="$(AUTOPILOT_DATA_DIR='' ap-data-dir "$p")" || continue
    printf '%s\t%s\n' "$d" "$p"
  done < <(ma_clones) | LC_ALL=C sort
}

# ma_newest <file-name> <clone>...: the clone whose old file of that name is newest
function ma_newest() {
  local name="$1" best="" bt=-1 t c; shift
  for c in "$@"; do
    [[ -f "$c/dev/$name" ]] || continue
    t="$(ma_mtime "$c/dev/$name")"
    if (( t > bt )); then bt="$t"; best="$c"; fi
  done
  printf '%s' "$best"
}

# ma_each_group <callback>: calls <callback> <data dir> <clone>... for every data dir that has old files and no marker
function ma_each_group() {
  local cb="$1" d p cur="" clones=() fail=0
  while IFS=$'\t' read -r d p; do
    [[ -n "$d" ]] || continue
    if [[ "$d" != "$cur" ]]; then
      [[ -z "$cur" ]] || { [[ -f "$cur/migrated.json" ]] || "$cb" "$cur" "${clones[@]}" || fail=1; }
      cur="$d"; clones=()
    fi
    clones+=("$p")
  done < <(ma_groups)
  [[ -z "$cur" ]] || { [[ -f "$cur/migrated.json" ]] || "$cb" "$cur" "${clones[@]}" || fail=1; }
  return "$fail"
}

function ma_state_status() { jq -r '.status // ""' "$1" 2>/dev/null; }

# the plan for one group, one TAB-separated line per step (paths may hold spaces):
#   copy<TAB>what<TAB>from<TAB>to | merge<TAB>history<TAB>to | skip<TAB>what<TAB>why
function ma_plan_group() {
  local d="$1" c st sc cc any=""; shift
  sc="$(ma_newest .autopilot-state.json "$@")"
  cc="$(ma_newest .autopilot-config.json "$@")"
  if [[ -n "$sc" ]]; then
    st="$(ma_state_status "$sc/dev/.autopilot-state.json")"
    case "$st" in
      on|paused)
        if [[ -e "$d/state.json" ]]; then printf 'skip\tstate\t%s exists\n' "$d/state.json"
        else printf 'copyoff\tstate\t%s\t%s\n' "$sc/dev/.autopilot-state.json" "$d/state.json"; fi ;;
      *) if [[ -e "$d/state.json" ]]; then printf 'skip\tstate\t%s exists\n' "$d/state.json"
         else printf 'copy\tstate\t%s\t%s\n' "$sc/dev/.autopilot-state.json" "$d/state.json"; fi ;;
    esac
  fi
  if [[ -n "$cc" ]]; then
    if [[ -e "$d/config.json" ]]; then printf 'skip\tconfig\t%s exists\n' "$d/config.json"
    else printf 'copy\tconfig\t%s\t%s\n' "$cc/dev/.autopilot-config.json" "$d/config.json"; fi
  fi
  for c in "$@"; do [[ -f "$c/dev/.autopilot-history.jsonl" ]] && any=1; done
  if [[ -n "$any" ]]; then
    printf 'merge\thistory\t%s\n' "$d/history.jsonl"
  fi
}

function ma_dry_group() { local d="$1"; shift; echo "== $d (clones: $*)"; ma_plan_group "$d" "$@" | tr '\t' ' ' | sed 's/^/  /'; }

function ma_json_array() { if [[ $# -eq 0 ]]; then echo '[]'; else printf '%s\n' "$@" | jq -R . | jq -s .; fi; }

function ma_apply_group() {
  local d="$1" verb what a b c copied=() skipped=() hist=() rc=0
  shift
  ap-mkdir "$d"; [[ -d "$d" ]] || { echo "cannot create $d" >&2; return 1; }
  while IFS=$'\t' read -r verb what a b; do
    case "$verb" in
      copy)
        { ( umask 077; cp "$a" "$b.tmp.$$" ) && chmod 600 "$b.tmp.$$" && mv "$b.tmp.$$" "$b" && copied+=("$b"); } || { echo "copy failed: $a" >&2; rc=1; rm -f "$b.tmp.$$"; } ;;
      copyoff)
        { ( umask 077; jq '.status = "off" | .paused_at = null | .dispatch_clone_path = null | .dispatch_clone_paths = {} | .slots = {}
              | .busy_since = null | .current_task = null | .next_wake_at = null' "$a" > "$b.tmp.$$" ) \
          && chmod 600 "$b.tmp.$$" && mv "$b.tmp.$$" "$b" && copied+=("$b") && skipped+=("state: the autopilot was on or paused in $a; copied as off"); } \
          || { echo "copy failed: $a" >&2; rc=1; rm -f "$b.tmp.$$"; } ;;
      merge)
        hist=(); [[ -f "$a" ]] && hist+=("$a")
        for c in "$@"; do [[ -f "$c/dev/.autopilot-history.jsonl" ]] && hist+=("$c/dev/.autopilot-history.jsonl"); done
        { ( umask 077; awk 1 "${hist[@]}" | { grep -v '^[[:space:]]*$' || true; } | LC_ALL=C sort -u > "$a.tmp.$$" ) \
          && chmod 600 "$a.tmp.$$" && mv "$a.tmp.$$" "$a" && copied+=("$a"); } || { echo "history merge failed: $a" >&2; rc=1; rm -f "$a.tmp.$$"; } ;;
      skip) skipped+=("$what: $a") ;;
    esac
  done < <(ma_plan_group "$d" "$@")
  if (( rc != 0 )); then echo "not migrated $d: a step failed, so no marker was written and it is still due" >&2; return 1; fi
  ( umask 077; jq -n --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson c "$(ma_json_array ${copied[@]+"${copied[@]}"})" \
      --argjson s "$(ma_json_array ${skipped[@]+"${skipped[@]}"})" --argjson f "$(ma_json_array "$@")" \
      '{migrated_at: $at, clones: $f, copied: $c, skipped: $s}' > "$d/migrated.json" ) && chmod 600 "$d/migrated.json"
  echo "migrated $d: copied ${#copied[@]} file(s)"
  for c in ${skipped[@]+"${skipped[@]}"}; do echo "  note: $c"; done
}

function ma_detect() {
  ma_paths || return 2
  local n=0 d p
  while IFS=$'\t' read -r d p; do
    [[ -n "$d" && ! -f "$d/migrated.json" ]] && n=$((n + 1))
  done < <(ma_groups)
  (( n > 0 ))
}

function ma_verify() {
  ma_paths || return 2
  local d p bad=0
  while IFS=$'\t' read -r d p; do
    [[ -n "$d" ]] || continue
    [[ -f "$d/migrated.json" ]] || { echo "not migrated: $p -> $d"; bad=1; }
  done < <(ma_groups)
  (( bad == 0 )) && echo "autopilot data is in the repo data directories"
  return "$bad"
}

function ma_rollback() {
  ma_paths || return 2
  local d p f seen="" ts rc=0 st
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  while IFS=$'\t' read -r d p; do
    [[ -n "$d" && "$seen" != *"|$d|"* ]] || continue
    seen="$seen|$d|"
    [[ -f "$d/migrated.json" ]] || continue
    st="$(ma_state_status "$d/state.json")"
    case "$st" in on|paused) echo "not rolled back $d: the autopilot is $st there; run /autopilot off first" >&2; rc=1; continue ;; esac
    while IFS= read -r f; do
      [[ -n "$f" && -f "$f" ]] && mv "$f" "$f.rolled-back-$ts"
    done < <(jq -r '.copied[]?' "$d/migrated.json" 2>/dev/null)
    mv "$d/migrated.json" "$d/migrated.json.rolled-back-$ts"
    echo "rolled back $d (files set aside as *.rolled-back-$ts, nothing deleted)"
  done < <(ma_groups)
  return "$rc"
}

function ma_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    title) echo "autopilot data by repo" ;;
    detect) ma_detect ;;
    dry-run) ma_paths || { echo "no registry; nothing to migrate"; return 0; }; ma_each_group ma_dry_group ;;
    questions) return 0 ;;
    answer) echo "no open questions" >&2; return 2 ;;
    apply) ma_paths || return 0; ma_each_group ma_apply_group ;;
    verify) ma_verify ;;
    rollback) ma_rollback ;;
    *) echo "usage: $(basename "$0") title|detect|dry-run|questions|answer|apply|verify|rollback" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ma_main "$@"
  exit $?
fi
