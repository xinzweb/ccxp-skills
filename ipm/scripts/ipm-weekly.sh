#!/usr/bin/env bash
# ipm/scripts/ipm-weekly.sh — /ipm step 0's Monday and step 5's ipm-weekly.md skeleton.
#
#   ipm-weekly.sh monday [DATE]
#     Print the Monday on or before DATE (default today): this IPM's ${SCHEDULED}.
#
#   ipm-weekly.sh render --scheduled YYYY-MM-DD [--duration TEXT] [--queue dev/TODO/queue.md]
#                        [--todo-dir dev/TODO] [--journal-dir dev/JOURNAL] [--replace]
#                        [--commit T<id> "<why>"]... [--cut T<id> "<reason>"]...
#                        [--prev-ipm YYYY-MM-DD --candidate T<id> "<prior reason>" "<disposition>"]...
#                        [--note TEXT]...
#     Write dev/JOURNAL/<scheduled>-ipm-weekly.md and stamp `scheduled:` on every --commit task.
#     - Task cells are `[T<id>](<issue url>) — <title>` (taskid-mdlink); Status, Est and Deadline
#       come from the task's frontmatter (`—` when empty); rows follow queue.md order, a task not
#       listed there goes last in the order given.
#     - A `/task stage` stub (`**Status**: Pre-IPM staging`) is revised in place: the marker is
#       dropped, its `## Candidates` kept. No stub: the file is created. A committed file is
#       refused (exit 4) unless --replace.
#     - `scheduled: <scheduled>` is always overwritten on each --commit task (carry-over, pick,
#       claimed or not). Cuts are not touched here: ipm-cut.sh advances them.
#
# Output, one line per fact, tab separated:
#   weekly<TAB><path><TAB>created|revised|replaced
#   scheduled<TAB><id><TAB><old><TAB><new><TAB>set|same
#   missing<TAB><id>            (no dev/TODO file; nothing is written; exit 3)
#   nofrontmatter<TAB><id>      (task file does not start with ---; nothing is written; exit 3)
# Exit: 0 ok, 2 usage, 3 missing or frontmatter-less task file or no owner/repo in origin, 4 committed file already there.
set -euo pipefail

_IPM_WEEKLY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$_IPM_WEEKLY_DIR/ipm-cut.sh"
# shellcheck source=/dev/null
source "$_IPM_WEEKLY_DIR/../../_taskid/url.sh"

# url.sh derives owner/repo by stripping up to `github.com`, so an SSH host alias remote
# (git@github-work:owner/repo) comes out whole and the link falls back to a broken search URL.
# Take the last two path segments of origin instead; the same for every remote spelling.
function taskid-repo-slug() {
  local url repo rest owner
  url="$(git -C "${TASKID_REPO:-.}" remote get-url origin 2>/dev/null)" || return 1
  url="${url%.git}"; url="${url%/}"
  repo="${url##*/}"; rest="${url%/*}"; owner="${rest##*[/:]}"
  [ -n "$owner" ] && [ -n "$repo" ] && [ "$owner" != "$rest" ] || return 1
  printf '%s/%s\n' "$owner" "$repo"
}

# need <count> <flag> "$@": fail unless "$@" holds at least <count> words.
function _ipm_weekly_need() {
  local n="$1" flag="$2"; shift 2
  [ $# -ge "$n" ] || { echo "ipm-weekly: $flag needs a value" >&2; return 2; }
}

function _ipm_weekly_cell() { printf '%s' "$1" | tr '\n\r' '  ' | sed 's/|/\\|/g'; }

function _ipm_weekly_dow() { bash "$_IPM_WEEKLY_DIR/../../_date/date.sh" dow "$1"; }

# Task cell: `[T<id>](url) — title`.
function _ipm_weekly_task_cell() {
  local id="$1" tf="$2" link title
  link="$(taskid-mdlink "$id")"
  title="$(_ipm_cut_title "$tf")"
  if [ -n "$title" ]; then _ipm_weekly_cell "$link — $title"; else printf '%s' "$link"; fi
}

function _ipm_weekly_or_dash() { if [ -n "$1" ]; then _ipm_weekly_cell "$1"; else printf '—'; fi; }

# Print the committed-table rows in queue.md order (stable; unlisted tasks last).
# $1 queue file, then one task id per line on stdin; a queue entry reads `- [T<id>](...)`.
function _ipm_weekly_order() {
  local queue="$1" id pos n=0
  while IFS= read -r id; do
    n=$((n + 1))
    pos=""
    [ -f "$queue" ] && pos="$(grep -n -m1 -E -- "^[-*][[:space:]]+\\[$id\\]\\(" "$queue" | cut -d: -f1 || true)"
    printf '%s\t%s\t%s\n' "${pos:-999999}" "$n" "$id"
  done | sort -n -k1,1 -k2,2 | cut -f3-
}

# The `/task stage` stub marker line, as _ipm/current.sh reads it but anchored to the header line.
_IPM_WEEKLY_MARKER='^\*\*Status\*\*:.*Pre-IPM staging'

# Exit 2 on a repeated --commit or --cut id, or one id both committed and cut.
# (Space-delimited sets, not associative arrays: macOS ships bash 3.2.)
function _ipm_weekly_check_ids() {
  local id c=" " x=" "
  for id in ${cids[@]+"${cids[@]}"}; do
    case "$c" in *" $id "*) echo "ipm-weekly: $id is committed twice" >&2; return 2 ;; esac
    c="$c$id "
  done
  for id in ${xids[@]+"${xids[@]}"}; do
    case "$c" in *" $id "*) echo "ipm-weekly: $id is both committed and cut" >&2; return 2 ;; esac
    case "$x" in *" $id "*) echo "ipm-weekly: $id is cut twice" >&2; return 2 ;; esac
    x="$x$id "
  done
}

# Path of the task file resolved for $1 (fids/fpaths are the caller's parallel arrays).
function _ipm_weekly_file() {
  local k
  for k in "${!fids[@]}"; do
    if [ "${fids[$k]}" = "$1" ]; then printf '%s' "${fpaths[$k]}"; return 0; fi
  done
  return 1
}

function ipm-weekly() {
  local cmd="${1:-}"
  case "$cmd" in
    -h|--help) sed -n '2,27p' "${BASH_SOURCE[0]}"; return 0 ;;
    monday)
      shift
      [ $# -le 1 ] || { echo "ipm-weekly: monday takes at most one date" >&2; return 2; }
      bash "$_IPM_WEEKLY_DIR/../../_date/date.sh" monday "$@" ;;
    render) shift; _ipm_weekly_render "$@" ;;
    *) echo "ipm-weekly: usage: ipm-weekly.sh monday [DATE] | render --scheduled DATE ... (see --help)" >&2; return 2 ;;
  esac
}

function _ipm_weekly_render() {
  local todo="dev/TODO" journal="dev/JOURNAL" queue="dev/TODO/queue.md" scheduled="" duration="" prev="" replace=0
  local -a cids=() cwhy=() xids=() xwhy=() kids=() kprior=() kdisp=() notes=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --scheduled) _ipm_weekly_need 2 --scheduled "$@" || return 2; scheduled="$2"; shift 2 ;;
      --duration) _ipm_weekly_need 2 --duration "$@" || return 2; duration="$2"; shift 2 ;;
      --queue) _ipm_weekly_need 2 --queue "$@" || return 2; queue="$2"; shift 2 ;;
      --todo-dir) _ipm_weekly_need 2 --todo-dir "$@" || return 2; todo="$2"; shift 2 ;;
      --journal-dir) _ipm_weekly_need 2 --journal-dir "$@" || return 2; journal="$2"; shift 2 ;;
      --prev-ipm) _ipm_weekly_need 2 --prev-ipm "$@" || return 2; prev="$2"; shift 2 ;;
      --note) _ipm_weekly_need 2 --note "$@" || return 2; notes+=("$2"); shift 2 ;;
      --replace) replace=1; shift ;;
      --commit|--cut)
        _ipm_weekly_need 3 "$1 <id> <text>" "$@" || return 2
        [[ "$2" =~ ^T[0-9]{8}-[0-9]{6}$ ]] || { echo "ipm-weekly: bad task id: $2" >&2; return 2; }
        if [ "$1" = --commit ]; then cids+=("$2"); cwhy+=("$3"); else xids+=("$2"); xwhy+=("$3"); fi
        shift 3 ;;
      --candidate)
        _ipm_weekly_need 4 "--candidate <id> <prior reason> <disposition>" "$@" || return 2
        [[ "$2" =~ ^T[0-9]{8}-[0-9]{6}$ ]] || { echo "ipm-weekly: bad task id: $2" >&2; return 2; }
        kids+=("$2"); kprior+=("$3"); kdisp+=("$4"); shift 4 ;;
      -h|--help) sed -n '2,27p' "${BASH_SOURCE[0]}"; return 0 ;;
      *) echo "ipm-weekly: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  [[ "$scheduled" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "ipm-weekly: --scheduled YYYY-MM-DD is required" >&2; return 2; }
  [ "$(_ipm_weekly_dow "$scheduled" 2>/dev/null)" = 1 ] || { echo "ipm-weekly: --scheduled must be a Monday: $scheduled" >&2; return 2; }
  if [ "${#kids[@]}" -gt 0 ]; then
    [[ "$prev" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "ipm-weekly: --candidate needs --prev-ipm YYYY-MM-DD" >&2; return 2; }
  fi

  _ipm_weekly_check_ids || return 2

  # Resolve every task file before writing anything.
  local i id tf missing=0
  local -a fids=() fpaths=()
  for id in ${cids[@]+"${cids[@]}"} ${xids[@]+"${xids[@]}"} ${kids[@]+"${kids[@]}"}; do
    _ipm_weekly_file "$id" >/dev/null || {
      tf="$(ls "$todo/$id"-*.md 2>/dev/null | head -1 || true)"
      if [ -z "$tf" ]; then printf 'missing\t%s\n' "$id"; missing=1
      elif [ "$(sed -n 1p "$tf")" != --- ]; then printf 'nofrontmatter\t%s\n' "$id"; missing=1
      else fids+=("$id"); fpaths+=("$tf"); fi
    }
  done
  [ "$missing" -eq 0 ] || return 3
  taskid-repo-slug >/dev/null || { echo "ipm-weekly: cannot read owner/repo from this repo's origin remote (links need it)" >&2; return 3; }

  local friday out state="created" had_stub=0
  friday="$(_ipm_cut_add_days "$scheduled" 4)"
  out="$journal/${scheduled}-ipm-weekly.md"
  if [ -e "$out" ]; then
    if grep -qiE "$_IPM_WEEKLY_MARKER" "$out"; then state=revised; had_stub=1
    elif [ "$replace" -eq 1 ]; then state=replaced
    else echo "ipm-weekly: $out is already committed (use --replace to rewrite it)" >&2; return 4
    fi
  fi

  local body committed="" row=0 line cid why st est dl
  body="$(mktemp)"
  if [ "${#cids[@]}" -gt 0 ]; then
    printf '%s\n' "${cids[@]}" > "$body.in"
    while IFS= read -r cid; do
      row=$((row + 1)); tf="$(_ipm_weekly_file "$cid")"
      for i in "${!cids[@]}"; do [ "${cids[$i]}" = "$cid" ] && why="${cwhy[$i]}"; done
      st="$(_ipm_cut_fm "$tf" status)"; est="$(_ipm_cut_fm "$tf" estimation)"; dl="$(_ipm_cut_fm "$tf" deadline)"
      committed+="$(printf '| %d | %s | %s | %s | %s | %s |' "$row" "$(_ipm_weekly_task_cell "$cid" "$tf")" \
        "$(_ipm_weekly_or_dash "$st")" "$(_ipm_weekly_or_dash "$est")" "$(_ipm_weekly_or_dash "$dl")" "$(_ipm_weekly_or_dash "$why")")"$'\n'
    done < <(_ipm_weekly_order "$queue" < "$body.in")
    rm -f "$body.in"
  else
    committed="| (none) | | | | | |"$'\n'
  fi

  {
    printf '## Committed this iteration\n\n'
    # shellcheck disable=SC2016
    printf '*One list, in `queue.md` order. Carry-overs are In Progress / Review / claimed tasks (always carried); `Est` is story points.*\n\n'
    printf '| # | Task | Status | Est | Deadline | Why |\n|---|------|--------|-----|----------|-----|\n'
    printf '%s' "$committed"
  } > "$body"

  local sec_candidates="" sec_mid sec_cut sec_notes
  if [ "${#kids[@]}" -gt 0 ]; then
    sec_candidates="$(printf '## Carry-over candidates (deferred at %s)\n\n| Task | Prior cut reason | Disposition this IPM |\n|------|------------------|----------------------|\n' "$prev")"$'\n'
    for i in "${!kids[@]}"; do
      sec_candidates+="$(printf '| %s | %s | %s |' "$(_ipm_weekly_task_cell "${kids[$i]}" "$(_ipm_weekly_file "${kids[$i]}")")" \
        "$(_ipm_weekly_cell "${kprior[$i]}")" "$(_ipm_weekly_cell "${kdisp[$i]}")")"$'\n'
    done
  fi
  sec_mid="$(printf '## Mid-week additions (appended after IPM commit)\n\n| # | Task | Est | Added | Why this iteration |\n|---|------|-----|-------|--------------------|\n| (none yet) | | | | |')"
  sec_cut="$(printf '## Considered but cut\n\n| Task | Reason |\n|------|--------|')"$'\n'
  if [ "${#xids[@]}" -gt 0 ]; then
    for i in "${!xids[@]}"; do
      sec_cut+="$(printf '| %s | %s |' "$(_ipm_weekly_task_cell "${xids[$i]}" "$(_ipm_weekly_file "${xids[$i]}")")" "$(_ipm_weekly_cell "${xwhy[$i]}")")"$'\n'
    done
  else
    sec_cut+="| (none) | — |"$'\n'
  fi
  sec_notes=$'## Notes\n\n'
  if [ "${#notes[@]}" -gt 0 ]; then
    for line in "${notes[@]}"; do sec_notes+="- $line"$'\n'; done
  else
    sec_notes+="- (none)"$'\n'
  fi

  # Assemble: title and header, committed table, stub remainder, then the sections still missing.
  local full title rest="" hdr
  full="$(mktemp)"
  title="# Weekly Focus: $scheduled (Mon) → $friday (Fri)"
  if [ "$had_stub" -eq 1 ]; then
    line="$(grep -m1 '^# ' "$out" || true)"; [ -z "$line" ] || title="$line"
    rest="$(grep -v -iE "$_IPM_WEEKLY_MARKER" "$out" | sed '1{/^# /d;}' | cat -s | sed '/./,$!d' || true)"
  fi
  hdr="$(printf '**Scheduled**: %s' "$scheduled")"
  [ -z "$duration" ] || hdr+=$'\n'"**IPM duration**: $duration"
  {
    printf '%s\n\n%s\n\n' "$title" "$hdr"
    cat "$body"
    if [ -n "$rest" ]; then printf '\n%s\n' "$rest"; fi
    if [ -n "$sec_candidates" ] && ! grep -q '^## Carry-over candidates' <<<"$rest"; then printf '\n%s' "$sec_candidates"; fi
    grep -q '^## Mid-week additions' <<<"$rest" || printf '\n%s\n' "$sec_mid"
    grep -q '^## Considered but cut' <<<"$rest" || printf '\n%s' "$sec_cut"
    grep -q '^## Notes' <<<"$rest" || printf '\n%s' "$sec_notes"
  } > "$full"
  mkdir -p "$journal"
  cat "$full" > "$out"
  rm -f "$body" "$full"
  printf 'weekly\t%s\t%s\n' "$out" "$state"

  local old
  for id in ${cids[@]+"${cids[@]}"}; do
    tf="$(_ipm_weekly_file "$id")"
    old="$(_ipm_cut_fm "$tf" scheduled)"
    if [ "$old" = "$scheduled" ]; then
      printf 'scheduled\t%s\t%s\t%s\tsame\n' "$id" "$old" "$scheduled"
    else
      _ipm_cut_set_scheduled "$tf" "$scheduled"
      printf 'scheduled\t%s\t%s\t%s\tset\n' "$id" "$old" "$scheduled"
    fi
  done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ipm-weekly "$@"
fi
