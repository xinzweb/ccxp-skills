#!/usr/bin/env bash
# _queue/queue-op.sh — the mechanical half of /task stage, /task top and /task bottom:
# resolve task ids to dev/TODO files, expand blocker chains, edit queue.md
# through queue.sh (never by hand) and print the confirmation block. Landing
# the change (branch, PR, merge) stays with the skill (_gh/land.sh, /pr address).
#
#   queue-op.sh stage   [--repo DIR] [--dry-run] T<id>...
#   queue-op.sh top     [--repo DIR] [--dry-run] [--before T<id>] T<id>...
#   queue-op.sh bottom  [--repo DIR] [--dry-run] T<id>...
#
# --repo DIR (default .) holds dev/TODO/: a directory, or a registry
# name/alias resolved by `repo-resolve` (_repos/resolve.sh). Only --dry-run without --repo reads the
# active-repo pointer of `/repo switch` (a preview of another clone's queue); a real
# run always acts on the cwd repo, so /drive and /task new are never redirected by
# a pointer another session set on the same profile. Every id must resolve to exactly one
# dev/TODO/T<id>-*.md BEFORE queue.md is touched; any failure leaves it as it was.
#   stage   adds missing ids: appended, or immediately before the frontmost queued
#           task that depends on it (derived: a `depends_on:` naming it).
#           Never moves a queued id.
#   top     expands each id into its `depends_on:` chain
#           (dependencies first, 10 hops max, cycle = exit 4), then moves the list to the front (first
#           listed wins slot 1) or, with --before, immediately above T<id>
#           (which must already be queued), keeping list order.
#   bottom  moves the ids to the back (first listed wins the very last slot).
# A repeated id keeps its first occurrence. --dry-run computes and prints but
# does not write queue.md.
# stdout: the confirmation block, then `CHANGED=0|1` and `UNTRACKED=<paths>`
# (task files HEAD does not hold at that path, and the parked path a revived one left; repo-relative, space separated: pass them
# to land.sh). Prose diagnostics go to stderr.
# Exit: 0 ok, 1 unresolvable id / --before target not queued, 2 usage,
# 3 stage had nothing to add, 4 blocker cycle, chain over 10 hops, or the
# --before target inside the expanded list, 7 a real run refused: the cwd is in another repo than the session's active repo and
# no --repo was given (T20261217-350760; nothing was created, stderr names both repos and the way out).
set -euo pipefail

QO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./queue.sh
source "$QO_DIR/queue.sh"
# shellcheck source=../_repos/active.sh
source "$QO_DIR/../_repos/active.sh"
# shellcheck source=../task/scripts/_lib.sh
source "$QO_DIR/../task/scripts/_lib.sh"   # todo-deps, todo-dependants (derived dependants, T20261125-361713)

QO_ID_RE='T[0-9]+-[0-9]+'
QO_TAB=$'\t'

function qo_die() { local code="$1"; shift; printf 'queue-op.sh: %s\n' "$*" >&2; exit "$code"; }
function qo_usage() {
  printf 'usage: queue-op.sh stage|bottom [--repo DIR] [--dry-run] T<id>...\n       queue-op.sh top [--repo DIR] [--dry-run] [--before T<id>] T<id>...\n' >&2
  exit 2
}

# ---- task files -------------------------------------------------------------
# qo_file <id>: the single dev/TODO/<id>-*.md path, or '' when none/ambiguous.
function qo_file() {
  local f found="" n=0
  for f in "$REPO/dev/TODO/$1"-*.md; do
    [ -e "$f" ] || continue
    found="$f"; n=$((n+1))
  done
  [ "$n" -eq 1 ] && printf '%s' "$found"
  return 0
}

# qo_resolve <id>: file path on stdout; exit 1 (after a diagnosis) if unresolvable.
function qo_resolve() {
  local id="$1" f
  f="$(qo_file "$id")"
  if [ -z "$f" ]; then
    if [ -n "$(compgen -G "$REPO/dev/TODO/$id-*.md" || true)" ]; then
      qo_die 1 "$id matches several files in dev/TODO/"
    fi
    (cd "$REPO" && bash "$QO_DIR/../_taskid/in-this-repo.sh" "$id") >&2 || true
    qo_die 1 "$id does not resolve to a file in dev/TODO/ of $REPO"
  fi
  printf '%s' "$f"
}

function qo_fm() { # <file> <field>: one frontmatter value ('' if absent)
  awk -v f="$2" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && index($0, f ":") == 1 { sub("^" f ":[ ]*", ""); print; exit }' "$1"
}

# Title: the H1 minus a leading "T<id>:" (falls back to the slug).
function qo_title() {
  local file="$1" id="$2" t
  t="$(awk '/^# / { sub(/^# /, ""); print; exit }' "$file")"
  t="$(sed -E "s/^${id}:? *//" <<<"$t")"
  if [ -z "$t" ]; then t="${file##*/}"; t="${t#"$id"-}"; t="${t%.md}"; fi
  printf '%s' "$t" | tr '\t' ' '
}

# ---- queue views ------------------------------------------------------------
# qo_entries: "<n><TAB><id><TAB><title>" per queue line of $QT, in order.
function qo_entries() {
  local pat='^- \[([^]]+)\]\(([^)]+)\): (.*)$' line n=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in "- ["*) ;; *) continue ;; esac
    [[ "$line" =~ $pat ]] || continue
    n=$((n+1))
    printf '%s\t%s\t%s\n' "$n" "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}"
  done < "$QT"
}
function qo_total() { grep -c '^- \[' "$QT" || true; }

# ---- blocker chain (top) ----------------------------------------------------
# qo_chain <id>: ids in dependency order, deepest dependency first, <id> last.
# Walks todo-deps (depends_on); an id with no
# open file (closed or in another repo) is not followed. Runs in a subshell
# ($(...)), so its globals never leak.
QO_ORDER=() QO_PATH=" " QO_DONE=" "
function qo_chain() {
  QO_ORDER=() QO_PATH=" $1 " QO_DONE=" "
  qo_chain_visit "$1" 0 "$1"
  printf '%s\n' "${QO_ORDER[@]}"
}
function qo_chain_visit() { # <id> <depth> <goal>: post-order DFS, 10 hops max
  local id="$1" depth="$2" goal="$3" dep
  while IFS= read -r dep; do
    [ -n "$dep" ] && [ -n "$(qo_file "$dep")" ] || continue
    case "$QO_PATH" in *" $dep "*) qo_die 4 "blocker cycle through $dep starting at $goal" ;; esac
    [ "$((depth+1))" -le 10 ] || qo_die 4 "blocker chain of $goal is longer than 10 hops (cycle or data error)"
    case "$QO_DONE" in *" $dep "*) continue ;; esac
    QO_PATH="${QO_PATH}${dep} "
    qo_chain_visit "$dep" "$((depth+1))" "$goal"
    QO_PATH="${QO_PATH%"$dep "}"
  done < <(todo-deps "$(qo_file "$id")")
  QO_DONE="${QO_DONE}${id} "
  QO_ORDER+=("$id")
}

# ---- state ------------------------------------------------------------------
IDS=() EXP=() NOTE=()   # given ids; expanded ids (top); "<id><TAB>blocker of <x>" notes

function qo_in() { local x="$1"; shift; local y; for y in "$@"; do [ "$x" = "$y" ] && return 0; done; return 1; }

function qo_note() { local l; for l in ${NOTE[@]+"${NOTE[@]}"}; do [ "${l%%"$QO_TAB"*}" = "$1" ] && printf ' %s' "[${l#*"$QO_TAB"}]"; done; return 0; }

function qo_line() { printf '%s. %s: %s%s\n' "$1" "$2" "$3" "$(qo_note "$2")"; }

function qo_show_range() { # <from> <to>
  local n id title
  while IFS=$'\t' read -r n id title; do
    [ "$n" -ge "$1" ] && [ "$n" -le "$2" ] && qo_line "$n" "$id" "$title"
  done < <(qo_entries)
  return 0
}

# ---- verbs ------------------------------------------------------------------
function qo_stage() {
  local id file title target
  for id in "${IDS[@]}"; do
    file="$(qo_file "$id")"; title="$(qo_title "$file" "$id")"
    if q_has "$QT" "$id"; then
      printf '%s: already at position %s of %s — no change\n' "$id" "$(q_pos "$QT" "$id")" "$(qo_total)"
      continue
    fi
    target="$(qo_frontmost_blocked "$id" "$file")"
    if [ -n "$target" ]; then
      q_insert_before "$QT" "$id" "${file##*/}" "$title" "$target"
      printf '%s: inserted at position %s of %s, immediately before %s (it blocks %s)\n' "$id" "$(q_pos "$QT" "$id")" "$(qo_total)" "$target" "$target"
    else
      q_append "$QT" "$id" "${file##*/}" "$title"
      printf '%s: appended at position %s of %s\n' "$id" "$(q_pos "$QT" "$id")" "$(qo_total)"
    fi
  done
}

# Frontmost queued task that depends on <id> (derived by todo-dependants: a
# `depends_on:` naming it); '' if none.
function qo_frontmost_blocked() {
  local id="$1" n tid title deps
  deps="$(todo-dependants "$id" "$REPO/dev/TODO")"
  [ -n "$deps" ] || return 0
  while IFS=$'\t' read -r n tid title; do
    [ "$tid" != "$id" ] || continue
    if grep -qx "$tid" <<<"$deps"; then printf '%s' "$tid"; return 0; fi
  done < <(qo_entries)
  return 0
}

function qo_top() {
  local i id file first tpos
  if [ -n "$BEFORE" ]; then
    for id in "${EXP[@]}"; do               # forward: each insert lands below the earlier ones
      file="$(qo_file "$id")"
      q_insert_before "$QT" "$id" "${file##*/}" "$(qo_title "$file" "$id")" "$BEFORE"
    done
    first="$(q_pos "$QT" "${EXP[0]}")"; tpos="$(q_pos "$QT" "$BEFORE")"
    printf 'New order around %s:\n' "$BEFORE"
    qo_show_range "$((first > 1 ? first - 1 : 1))" "$tpos"
  else
    for ((i=${#EXP[@]}-1; i>=0; i--)); do   # reverse so the first listed ends up first
      id="${EXP[$i]}"; file="$(qo_file "$id")"
      q_top "$QT" "$id" "${file##*/}" "$(qo_title "$file" "$id")"
    done
    printf 'New queue order:\n'
    qo_show_range 1 "$(( ${#EXP[@]} + 2 ))"
  fi
}

function qo_bottom() {
  local i id file total
  for ((i=${#IDS[@]}-1; i>=0; i--)); do
    id="${IDS[$i]}"; file="$(qo_file "$id")"
    q_bottom "$QT" "$id" "${file##*/}" "$(qo_title "$file" "$id")"
  done
  total="$(qo_total)"
  printf 'New queue order (tail):\n'
  qo_show_range "$(( total - ${#IDS[@]} > 1 ? total - ${#IDS[@]} : 1 ))" "$total"
}

# qo_ids_in_worktree <worktree>: every id must resolve in the fresh worktree (cut from origin/<default>); an id that exists only
# in the repo's own working tree or unpushed commits would fail later and leave the worktree and its branch behind, so release it now.
function qo_ids_in_worktree() {
  local wt="$1" id
  for id in "${IDS[@]}"; do
    compgen -G "$wt/dev/TODO/$id-*.md" >/dev/null && continue
    bash "$QO_DIR/../_worktree/self-isolate.sh" release "$wt" >&2 || true
    qo_die 1 "$id is not on origin's default branch of that repo (commit and push it first); the worktree $wt was released"
  done
}

# ---- main -------------------------------------------------------------------
function queue_op_main() {
  local verb="${1:-}" arg id DRY=0
  [ $# -gt 0 ] || qo_usage
  shift
  case "$verb" in stage|top|bottom) ;; *) qo_usage ;; esac
  REPO="" BEFORE=""
  while [ $# -gt 0 ]; do
    arg="$1"
    case "$arg" in
      --repo) [ $# -ge 2 ] || qo_usage; REPO="$2"; shift 2 ;;
      --dry-run) DRY=1; shift ;;
      --before)
        [ "$verb" = top ] && [ $# -ge 2 ] && [ -z "$BEFORE" ] || qo_usage
        [[ "$2" =~ ^$QO_ID_RE$ ]] || qo_usage
        BEFORE="$2"; shift 2 ;;
      -*) qo_usage ;;
      *)
        [[ "$arg" =~ ^$QO_ID_RE$ ]] || qo_usage
        qo_in "$arg" ${IDS[@]+"${IDS[@]}"} || IDS+=("$arg")
        shift ;;
    esac
  done
  [ ${#IDS[@]} -gt 0 ] || qo_usage
  EXPLICIT_REPO="$REPO"
  if [ -z "$REPO" ]; then
    REPO="."
    if [ "$DRY" = 1 ]; then
      # a preview reads the session's repo at its origin/<default> (the same view as /task list), never its working tree
      REPO="$(active-queue-dir)"
      if [ "$REPO" != "." ]; then
        printf 'queue-op.sh: dry run against the active repo %s\n' "$REPO" >&2
        REPO="$(active-snapshot "$REPO" 2>/dev/null)" || { printf 'queue-op.sh: no origin/<default> snapshot of %s; previewing its working tree\n' "$REPO" >&2; }
      fi
    else
      # a real run acts on the session's repo (T20261214-100864): the cwd repo, or, when the session acts on another repo,
      # its own worktree of that repo (never another live session's working tree); the caller commits and lands it there
      # a refusal (rc 7: the cwd repo is not the session's repo and no --repo was given) has said why on stderr; nothing was created
      local wrc=0
      REPO="$(active-work-root "${IDS[0]}" "queue-$verb-$(date +%Y%m%d%H%M%S)-$$")" || wrc=$?
      [ "$wrc" = 0 ] || { [ "$wrc" != 7 ] || exit 7; qo_die 1 "cannot open a worktree of the active repo"; }
      [ "$REPO" = "." ] || qo_ids_in_worktree "$REPO"
      [ "$REPO" = "." ] || printf 'queue-op.sh: real run in the worktree %s of the active repo; commit and land it from there, then release it (_worktree/self-isolate.sh release)\n' "$REPO" >&2
    fi
  fi
  # --repo also takes a registry name or alias (repo-resolve, T20261101-115518); an
  # existing directory is still used as given, so every old call keeps working.
  if [ ! -d "$REPO" ]; then
    local resolved
    resolved="$(todo-resolve-repo "$REPO")" || qo_die 2 "no such directory or repo: $REPO"
    REPO="$resolved"
    printf 'queue-op.sh: --repo resolved to %s\n' "$REPO" >&2
  fi
  REPO="$(cd "$REPO" && pwd)"
  # A real run with --repo naming ANOTHER repo that has an origin works in a worktree of it, never its working tree (T20261217-350760);
  # the cwd repo and a repo without origin (a scratch fixture) are written directly, as before.
  if [ "$DRY" = 0 ] && [ -n "$EXPLICIT_REPO" ] && ! active-same-checkout "$REPO" && ! active-is-linked-worktree "$REPO" && git -C "$REPO" remote get-url origin >/dev/null 2>&1; then
    # unknown ids stop here, before a worktree and a branch exist (a typo must not leave one behind)
    for id in "${IDS[@]}"; do qo_resolve "$id" >/dev/null; done
    local wt
    wt="$(active-work-root "${IDS[0]}" "queue-$verb-$(date +%Y%m%d%H%M%S)-$$" --repo "$REPO")" || qo_die 1 "cannot open a worktree of $REPO"
    REPO="$wt"
    qo_ids_in_worktree "$REPO"
    printf 'queue-op.sh: real run in the worktree %s of the --repo repo; commit and land it from there, then release it (_worktree/self-isolate.sh release)\n' "$REPO" >&2
  fi

  # Resolve everything before touching queue.md (all-or-nothing).
  local real="$REPO/dev/TODO/queue.md"
  for id in "${IDS[@]}"; do qo_resolve "$id" >/dev/null; done
  if [ -n "$BEFORE" ]; then
    qo_resolve "$BEFORE" >/dev/null
    { [ -f "$real" ] && q_has "$real" "$BEFORE"; } || qo_die 1 "$BEFORE is not in queue.md; /task stage it first or drop --before"
  fi
  if [ "$verb" = top ]; then
    local chain rev l k x
    for id in "${IDS[@]}"; do
      rev=(); chain="$(qo_chain "$id")"
      while IFS= read -r l; do [ -n "$l" ] && rev+=("$l"); done <<<"$chain"
      for ((k=0; k<${#rev[@]}; k++)); do
        x="${rev[$k]}"
        if [ "$k" -lt $((${#rev[@]} - 1)) ]; then NOTE+=("${x}${QO_TAB}blocker of ${rev[$((k+1))]}, pulled up"); fi
        qo_in "$x" ${EXP[@]+"${EXP[@]}"} || EXP+=("$x")
      done
    done
    if [ -n "$BEFORE" ] && qo_in "$BEFORE" "${EXP[@]}"; then
      qo_die 4 "$BEFORE is in the expanded list (it blocks a given task); --before it makes no sense"
    fi
    for id in "${EXP[@]}"; do qo_resolve "$id" >/dev/null; done
  fi

  # Work on a scratch copy; write back only on success.
  QT="$(mktemp)"
  trap 'rm -f "$QT"' EXIT
  if [ -f "$real" ]; then cat "$real" > "$QT"; else printf '%s\n' "$Q_HEADER" > "$QT"; fi
  local before_sum; before_sum="$(cksum < "$QT")"
  [ "$DRY" = 1 ] && printf 'DRY-RUN queue.md will not be written\n'
  case "$verb" in
    stage) qo_stage ;;
    top) qo_top ;;
    bottom) qo_bottom ;;
  esac
  local changed=0
  [ "$(cksum < "$QT")" = "$before_sum" ] || changed=1
  # A missing queue.md counts as changed once it is created.
  [ -f "$real" ] || changed=1
  if [ "$changed" = 1 ] && [ "$DRY" = 0 ]; then
    mkdir -p "$(dirname "$real")"; cat "$QT" > "$real"
  fi

  # UNTRACKED: every task file HEAD does not hold at this path (new, or moved here as a revived parked task
  # is), plus the parked path it left, so that landing the listed paths lands the move (T20261230-160769)
  local untracked="" rel old all=("${IDS[@]}")
  [ "$verb" = top ] && all=("${EXP[@]}")
  if git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    for id in "${all[@]}"; do
      rel="dev/TODO/$(qo_file "$id" | sed 's|.*/||')"
      git -C "$REPO" cat-file -e "HEAD:./$rel" 2>/dev/null && continue
      untracked="${untracked:+$untracked }$rel"
      old="dev/PARKING/${rel##*/}"
      if [ ! -e "$REPO/$old" ] && git -C "$REPO" cat-file -e "HEAD:./$old" 2>/dev/null; then
        # after `git mv` the old path is in no index entry and `git add` refuses it: unstage the move
        [ "$DRY" = 1 ] || git -C "$REPO" ls-files --error-unmatch -- "$old" >/dev/null 2>&1 \
          || git -C "$REPO" reset -q HEAD -- "$old" "$rel" >&2
        untracked="$untracked $old"
      fi
    done
  fi
  printf 'CHANGED=%s\nUNTRACKED=%s\n' "$changed" "$untracked"
  if [ "$verb" = stage ] && [ "$changed" = 0 ]; then return 3; fi
  return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  queue_op_main "$@"
fi
