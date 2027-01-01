#!/usr/bin/env bash
# Facts for `/task one` (T20261229-187730): "What's the ONE thing I can do, such that by doing it, everything
# else will be easier or unnecessary?" (Keller and Papasan, The ONE Thing). Read-only; the model judges, this
# script only collects what the open backlog says, so the answer rests on evidence and not on a guess.
#
#   todo-one.sh [--max N] [--repo <name|path>]
#     --max N   list at most N tasks (default 120); the rest are counted, not shown
#
# Output:
#   Backlog line (repo, open count, today)
#   one row per open task, queue order: pos | id | tier | status | deadline | epic | claim | deps | waits | title
#     deps  = open tasks that depend on it: direct/transitive (depends_on, inverse; a cycle is walked once)
#     waits = external depends_on entries (owner-decision, person:x, ...): the task stays listed, the owner may be the one to act
#     claim = mine | peer:<who> | reclaimable:<who>, "-" when unclaimed
#   Deadlines (soonest first), Waits that hold tasks (entry: ids), Read first (up to five ids)
# pos = the entry number in queue.md (an entry skipped as a duplicate or without a file leaves a gap); "+" = open task the queue does not list.
# Open = a dev/TODO file whose status is not Done/Revisit/Parked and whose type is not `event`.
set -euo pipefail

TODO_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./_lib.sh
source "$TODO_SCRIPTS_DIR/_lib.sh"

# _one-epics <root> — "id<TAB>E<n>" for every id a dev/EPICS/E*.md member line names.
function _one-epics() {
  local f e
  for f in "$1"/dev/EPICS/E[0-9]*.md; do
    [ -f "$f" ] || continue
    e="$(basename "$f" | grep -oE '^E[0-9]+')"
    grep -E '^-[[:space:]]' "$f" | grep -oE 'T[0-9]{8}-[0-9]{6}' | awk -v e="$e" '{print $0 "\t" e}' || true
  done
}

# _one-counts — stdin: "dep<TAB>dependant" edges; stdout: "id<TAB>direct<TAB>transitive" for every dep node.
function _one-counts() {
  awk -F'\t' '
    { kids[$1] = kids[$1] " " $2; nodes[$1] = 1 }
    function walk(n,   a, i, c) {
      c = split(kids[n], a, " ")
      for (i = 1; i <= c; i++) if (!(a[i] in seen)) { seen[a[i]] = 1; walk(a[i]) }
    }
    END {
      for (n in nodes) {
        delete seen; seen[n] = 1; walk(n)
        t = 0; for (k in seen) if (k != n) t++
        d = split(kids[n], a, " "); dd = 0; delete once
        for (i = 1; i <= d; i++) if (a[i] != n && !(a[i] in once)) { once[a[i]] = 1; dd++ }
        print n "\t" dd "\t" t
      }
    }'
}

function _one-days() { # <today> <date> -> signed days until date
  python3 -c 'import datetime,sys; print((datetime.date.fromisoformat(sys.argv[2])-datetime.date.fromisoformat(sys.argv[1])).days)' "$1" "$2" 2>/dev/null || true
}

# _one-open <root> <tmp> — open tasks in queue order (queued first, then files the queue misses) into
# <tmp>/open: pos<TAB>id<TAB>file, pos "+" = not in queue.md. Shared with todo-hands.sh.
function _one-open() {
  local dir="$1/dev/TODO" queue="$1/dev/TODO/queue.md" tmp="$2"
  local line parsed id f st pos=0 seen=" "
  : > "$tmp/open"; : > "$tmp/cand"
  if [ -f "$queue" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      parsed="$(todo-parse-queue-line "$line")" || continue
      pos=$((pos+1)); id="$(cut -f1 <<<"$parsed")"
      f="$dir/$(cut -f2 <<<"$parsed")"
      [ -f "$f" ] || continue
      case "$seen" in *" $id "*) continue ;; esac
      seen="$seen$id "
      printf '%s\t%s\t%s\n' "$pos" "$id" "$f" >> "$tmp/cand"
    done < "$queue"
  fi
  for f in "$dir"/T*.md; do
    [ -f "$f" ] || continue
    id="$(basename "$f" | grep -oE '^T[0-9]{8}-[0-9]{6}')" || continue
    case "$seen" in *" $id "*) continue ;; esac
    seen="$seen$id "
    printf '+\t%s\t%s\n' "$id" "$f" >> "$tmp/cand"
  done
  while IFS=$'\t' read -r pos id f; do
    st="$(todo-fm-get "$f" status | tr -d '\r')"
    case "$st" in Done*|Revisit*|Parked*) continue ;; esac
    [ "$(todo-task-type "$f")" = "event" ] && continue
    printf '%s\t%s\t%s\n' "$pos" "$id" "$f" >> "$tmp/open"
  done < "$tmp/cand"
}

# _one-graph <tmp> — dependency edges between the open tasks of <tmp>/open into <tmp>/edges, and the
# direct and transitive dependant counts into <tmp>/counts. Shared with todo-hands.sh.
function _one-graph() {
  local tmp="$1" open_ids pos id f d
  open_ids=" $(cut -f2 "$tmp/open" | tr '\n' ' ')"
  : > "$tmp/edges"
  while IFS=$'\t' read -r pos id f; do
    for d in $(todo-deps "$f"); do
      case "$open_ids" in *" $d "*) printf '%s\t%s\n' "$d" "$id" >> "$tmp/edges" ;; esac
    done
  done < "$tmp/open"
  _one-counts < "$tmp/edges" > "$tmp/counts"
}

function todo-one-main() {
  todo-repo-args "$@" || return $?
  set -- ${TODO_ARGS[@]+"${TODO_ARGS[@]}"}
  local max=120
  while [ $# -gt 0 ]; do
    case "$1" in
      --max) [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || { printf 'usage: --max needs a positive integer\n' >&2; return 2; }; max="$2"; shift ;;
      *) printf 'usage: todo-one.sh [--max N] [--repo <name|path>]\n' >&2; return 2 ;;
    esac
    shift
  done
  local explicit="${TODO_QUEUE_DIR:-}" root
  root="$(todo-default-queue-dir)"
  if [ -n "$TODO_REPO_ARG" ]; then todo-repo-root || return $?; root="$TODO_QUEUE_DIR"; explicit="$root"; fi
  { [ -n "$explicit" ] || [ "$root" = "." ]; } || printf '(backlog of the active repo %s; /repo switch --clear to reset)\n' "$(active-snapshot-label "$root")" >&2
  TODO_QUEUE_DIR="$root"   # todo-claim-state reads claims from the backlog being read, not from the cwd repo
  local dir="$root/dev/TODO" queue="$root/dev/TODO/queue.md"
  if [ ! -d "$dir" ]; then printf 'No dev/TODO directory at %s\n' "$root"; return 0; fi

  local tmp; tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'; trap - RETURN" RETURN
  local today="${SESSION_TODAY:-$(date +%F)}"

  # 1. open tasks in queue order
  local id f st pos d
  _one-open "$root" "$tmp"
  local n; n="$(wc -l < "$tmp/open" | tr -d ' ')"
  if [ "$n" -eq 0 ]; then printf 'No open tasks in %s\n' "$(active-snapshot-label "$root")"; return 0; fi

  # 2. dependency edges between open tasks, and the counts
  _one-graph "$tmp"
  _one-epics "$root" > "$tmp/epics"

  # 3. rows
  printf 'Backlog: %s | open: %s | today: %s\n' "$(active-snapshot-label "$root")" "$n" "$today"
  printf 'Task files: %s/dev/TODO\n' "$root"
  printf 'pos | id | tier | status | deadline | epic | claim | deps (direct/all) | waits | title\n'
  local shown=0 dl ep cl cnt waits title claimed
  : > "$tmp/deadlines"; : > "$tmp/waits"
  while IFS=$'\t' read -r pos id f; do
    st="$(todo-fm-get "$f" status | tr -d '\r' | cut -c1-40)"
    dl="$(todo-fm-get "$f" deadline | tr -d '\r"'"'"'' | sed -E 's/[[:space:]]*#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//')"
    ep="$(awk -F'\t' -v i="$id" '$1==i && !s[$2]++ {print $2}' "$tmp/epics" | paste -sd, - | sed 's/,/, /g')"
    cl="-"; claimed="$(todo-fm-get "$f" claimed_by | tr -d '\r"'"'"' ')"
    if [ -n "$claimed" ]; then cl="$(todo-claim-state "$id" "$TODO_LIB_REPO_ROOT")"; [ "$cl" = "unclaimed" ] && cl="-"; fi
    cnt="$(awk -F'\t' -v i="$id" '$1==i{print $2 "/" $3}' "$tmp/counts")"
    waits="$(todo-external "$f" | paste -sd, - | sed 's/,/, /g')"
    title="$(grep -m1 '^# ' "$f" | sed -E 's/^# T[0-9-]+:[[:space:]]*//' | tr -d '\r' | cut -c1-90)"
    [ -n "$dl" ] && printf '%s\t%s\t%s\n' "$dl" "$id" "$title" >> "$tmp/deadlines"
    while IFS= read -r d; do [ -n "$d" ] && printf '%s\t%s\n' "$d" "$id" >> "$tmp/waits"; done < <(todo-external "$f")
    if [ "$shown" -lt "$max" ]; then
      printf '%s | %s | %s | %s | %s | %s | %s | %s | %s | %s\n' "$pos" "$id" "$(todo-tier "$f")" "$st" "${dl:--}" "${ep:--}" "$cl" "${cnt:-0/0}" "${waits:--}" "$title"
      shown=$((shown+1))
    fi
  done < "$tmp/open"
  [ "$n" -gt "$shown" ] && printf '(%d more open tasks not shown)\n' $((n-shown))

  # 4. deadlines, soonest first
  if [ -s "$tmp/deadlines" ]; then
    printf 'Deadlines (soonest first):\n'
    local days dd t
    sort -t$'\t' -k1,1 "$tmp/deadlines" | while IFS=$'\t' read -r dd id t; do
      days="$(_one-days "$today" "$dd")"
      if [ -z "$days" ]; then t="$dd (unreadable date) $t"; printf '  %s %s\n' "$id" "$t"; continue; fi
      if [ "$days" -lt 0 ]; then printf '  %s %s (overdue %d days) %s\n' "$id" "$dd" $((-days)) "$t"
      elif [ "$days" -eq 0 ]; then printf '  %s %s (today) %s\n' "$id" "$dd" "$t"
      else printf '  %s %s (in %d days) %s\n' "$id" "$dd" "$days" "$t"; fi
    done
  fi

  # 5. external waits that hold tasks, grouped
  if [ -s "$tmp/waits" ]; then
    printf 'Waits that hold tasks:\n'
    awk -F'\t' '!seen[$1]++ {order[++k]=$1} {ids[$1] = ids[$1] (ids[$1]=="" ? "" : ", ") $2}
      END { for (i=1;i<=k;i++) print "  " order[i] ": " ids[order[i]] }' "$tmp/waits"
  fi

  # 6. what the model should read first: most dependants, then the queue head, five at most
  local picks
  picks="$(awk -F'\t' '$3>0 {print $3 "\t" $1}' "$tmp/counts" | sort -t$'\t' -k1,1nr -k2,2 | cut -f2 | head -3; cut -f2 "$tmp/open" | head -5)"
  printf 'Read first: %s\n' "$(awk '!s[$0]++' <<<"$picks" | head -5 | paste -sd' ' -)"
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  todo-one-main "$@"
fi
