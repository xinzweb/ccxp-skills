#!/usr/bin/env bash
# Shared parsing helpers for todo-list.sh / todo-next.sh (T20260914-359646).
# Sourceable only — no CLI dispatch of its own.
set -euo pipefail

# Parse one `- [T{id}](path): title` dev/TODO/queue.md line.
# Prints: id<TAB>relpath<TAB>title ; exits 1 (no output) if the line doesn't match.
function todo-parse-queue-line() {
  local line="$1"
  # A pattern variable, not an inline `=~` literal: bash's own parser (not
  # the regex engine) mis-tokenizes unquoted parens inside an inline `[[
  # =~ ]]` pattern containing a `[^]...]` bracket expression — confirmed by
  # a real failure while writing this function's own test (T20260914-359646).
  local pat='^- \[([^]]+)\]\(([^)]+)\): (.*)$'
  if [[ "$line" =~ $pat ]]; then
    printf '%s\t%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
    return 0
  fi
  return 1
}

# Read one YAML frontmatter field from a task file. Prints '' (exit 0) if
# the field is absent or the file has no frontmatter block.
function todo-fm-get() {
  local file="$1" field="$2"
  awk -v f="$field" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && $0 ~ "^"f":" { sub("^"f":[ ]?", ""); print; exit }
  ' "$file"
}

# --- gated tasks (not auto-pickable) ------------------------------------------
# One shared definition, used by todo-next.sh (--skip-gated) and autopilot-state.sh
# (eligible). todo-gated <status> [<task-file>] exits 0 when the task is not auto-pickable:
#   - it waits on an external condition (todo-external: a non-task-id entry of `depends_on:`
#     such as human, vpn, person:<alias>, ext:<text>, or an item of a legacy `needs:` list that
#     has not been migrated yet) (only when <task-file> is given); d101: same gate either way;
#   - or its status is a typed or prose `Blocked by` wait (`Blocked by person:..`, `ext:..`,
#     or no task id at all): a person or outside party, never a dependency.
# `Blocked by T<id>` (a legacy dependency status) is NOT a gate any more (epic E3,
# T20261124-112157): the compat reader turns it into a dependency, and auto-pick works the
# first open leaf of the chain (todo-deps.sh leaf). BLOCKED, SUPERVISED, "needs manual" and
# "sign-off" are plain prose, never a gate (d174, T20261124-381200).
function todo-gated() {
  local status="${1:-}" file="${2:-}"
  if printf '%s' "$status" | grep -qiE '(^|[^[:alpha:]])blocked by([^[:alpha:]]|$)'; then
    printf '%s' "$status" | grep -qiE 'blocked by[[:space:]]+(person|ext):' && return 0
    printf '%s' "$status" | grep -qE 'T[0-9]{8}-[0-9]{6}' || return 0
  fi
  if [ -n "$file" ] && [ -f "$file" ] && [ -n "$(todo-external "$file")" ]; then return 0; fi
  return 1
}

# Items of a task's `needs:` list (flow `[human, ext:vendor reply]` or block list form), one
# per line, quotes and blanks dropped. Prints nothing when absent or empty. Read-only.
function todo-needs() {
  local file="$1"
  tr -d '\r' < "$file" | awk '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && /^needs:/ { inn=1; line=$0; sub(/^needs:[ \t]*/, "", line); sub(/[ \t]+#.*$/, "", line); sub(/[ \t]+$/, "", line)
      gsub(/^\[|\]$/, "", line); n=split(line, a, ","); for (i=1;i<=n;i++) print a[i]; next }
    infm && inn && /^[[:space:]]*-/ { line=$0; sub(/^[[:space:]]*-[[:space:]]*/, "", line); sub(/[ \t]+#.*$/, "", line); print line; next }
    infm && inn && /^[[:space:]]*(#.*)?$/ { next }
    infm && inn { inn=0 }
  ' | sed -E "s/^[[:space:]]+//; s/[[:space:]]+\$//; s/^[\"']//; s/[\"']\$//" | grep -v '^$' || true
}

# External conditions a task waits on (d101, T20261211-215356): the non-task-id entries of
# its `depends_on:` list (human, vpn, owner-decision, person:<alias>, ext:<text>, ...) followed
# by the items of a legacy `needs:` list (read for one release), one per line, de-duplicated.
# Task ids are never printed (todo-deps does that). Prints nothing when there are none. Read-only.
# Two entry forms are machine-readable (drive/scripts/task-ready.sh, T20261215-142642): `pr:<n>` is met when that
# PR is merged or closed, `run:<id>` when that workflow run is completed; every other entry waits for the owner
# to drop it from the task file.
function todo-external() {
  local file="$1"
  {
    tr -d '\r' < "$file" | awk '
      NR==1 && $0=="---" { infm=1; next }
      infm && $0=="---" { exit }
      infm && /^depends_on:/ { indep=1; line=$0; sub(/^depends_on:[ \t]*/, "", line); sub(/[ \t]+#.*$/, "", line); sub(/[ \t]+$/, "", line)
        gsub(/^\[|\]$/, "", line); n=split(line, a, ","); for (i=1;i<=n;i++) print a[i]; next }
      infm && indep && /^[[:space:]]*-/ { line=$0; sub(/^[[:space:]]*-[[:space:]]*/, "", line); sub(/[ \t]+#.*$/, "", line); print line; next }
      infm && indep && /^[[:space:]]*(#.*)?$/ { next }
      infm && indep { indep=0 }
    ' | sed -E "s/^[[:space:]]+//; s/[[:space:]]+\$//; s/^[\"']//; s/[\"']\$//" | grep -v '^$' | grep -vE '^T[0-9]{8}-[0-9]{6}$' || true
    todo-needs "$file"
  } | awk '!seen[$0]++' || true
}

# --- dependencies (compat reader, epic E3, T20261124-320024) -------------------
# Prints the task ids a task depends on, one per line, de-duplicated: the ids in
# its `depends_on:` (flow `[T1, T2]` or block list form) followed by the ids in a
# legacy `status: Blocked by T..` (so old and new files read the same while
# several repos run different plugin versions). Prints nothing when it has none.
# A task with only `depends_on:` keeps its real status, so todo-gated never
# skips it; only the legacy status word does. Read-only.
function todo-deps() {
  local file="$1"
  {
    tr -d '\r' < "$file" | awk '
      NR==1 && $0=="---" { infm=1; next }
      infm && $0=="---" { exit }
      infm && /^depends_on:/ { indep=1; sub(/#.*$/, ""); print; next }
      infm && indep && /^[[:space:]]*-/ { sub(/#.*$/, ""); print; next }
      infm && indep && /^[[:space:]]*(#.*)?$/ { next }
      infm && indep { indep=0 }
    '
    local status
    status="$(todo-fm-get "$file" status)"
    case "$status" in
      [Bb]locked\ by*) printf '%s\n' "$status" ;;
    esac
  } | grep -oE 'T[0-9]{8}-[0-9]{6}' | awk '!seen[$0]++' || true
}

# --- legacy `blocks:` and derived dependants (T20261125-264487) ---------------
# `depends_on:` is the only authored relation. Dependants (what a task holds up)
# are derived from its inverse over the board. An old `blocks: [X]` line on task A
# still reads as "X depends on A" during the migration window (compat reader):
# it warns on stderr, never fails. `todo-deps.sh migrate` rewrites those lines.

# Ids named by a task's legacy `blocks:` line (flow or block list), one per line,
# de-duplicated. Silent; use todo-dependants for the warned, board-aware view.
function todo-legacy-blocks() {
  local file="$1"
  tr -d '\r' < "$file" | awk '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---" { exit }
    infm && /^blocks:/ { inb=1; sub(/#.*$/, ""); print; next }
    infm && inb && /^[[:space:]]*-/ { sub(/#.*$/, ""); print; next }
    infm && inb && /^[[:space:]]*(#.*)?$/ { next }
    infm && inb { inb=0 }
  ' | grep -oE 'T[0-9]{8}-[0-9]{6}' | awk '!seen[$0]++' || true
}

# Task ids that depend on <id>, one per line, de-duplicated, in board order:
# every task in <todo-dir> whose todo-deps names <id>, then the open ids in <id>'s
# own legacy `blocks:` line (one stderr warning per file carrying it). Read-only.
function todo-dependants() {
  local id="$1" dir="$2"
  _todo-dependants-raw "$id" "$dir" | awk '!seen[$0]++'
}
function _todo-dependants-raw() {
  local id="$1" dir="$2" own legacy x
  # One awk pass over the board (no per-file forks): every task whose depends_on
  # or legacy `Blocked by` status names <id>.
  local files=("$dir"/T*.md)
  if [ -f "${files[0]}" ]; then
    awk -v id="$id" '
      function flush() { if (hit && substr(base, 1, 16) != id) print substr(base, 1, 16); hit=0 }
      FNR==1 { flush(); infm=0; indep=0; closed=0; base=FILENAME; sub(/^.*\//, "", base) }
      { sub(/\r$/, "") }
      FNR==1 && $0=="---" { infm=1; next }
      infm && $0=="---" { infm=0; closed=1; next }
      !infm { next }
      /^depends_on:/ { indep=1; line=$0; sub(/#.*$/, "", line); if (index(line, id)) hit=1; next }
      indep && /^[[:space:]]*-/ { line=$0; sub(/#.*$/, "", line); if (index(line, id)) hit=1; next }
      indep && /^[[:space:]]*(#.*)?$/ { next }
      { indep=0 }
      /^status:[ \t]*[Bb]locked by/ { if (index($0, id)) hit=1 }
      END { flush() }
    ' "${files[@]}"
  fi
  own="$(compgen -G "$dir/${id}-*.md" | head -1 || true)"
  if [ -n "$own" ]; then
    legacy="$(todo-legacy-blocks "$own")"
    if [ -n "$legacy" ]; then
      printf 'warning: %s carries a legacy blocks: line; depends_on is the only authored field (migration: todo-deps.sh migrate, T20261125-366351)\n' "${own##*/}" >&2
      for x in $legacy; do
        if compgen -G "$dir/${x}-*.md" > /dev/null 2>&1; then printf '%s\n' "$x"; fi
      done
    fi
  fi
  return 0
}

# Claim-state verdict for one task id: mine|peer:<claimant>|reclaimable:<claimant>|unclaimed
# $2 (optional) overrides the repo root task_claim.sh is invoked from — tests
# pass a throwaway task file's directory; real callers omit it (defaults to
# this script's own repo root).
function todo-claim-state() {
  local id="$1" repo_root="${2:-$TODO_LIB_REPO_ROOT}"
  if [ "${CCXP_PEER_MODE:-1}" = "0" ]; then
    printf 'unclaimed\n'
    return 0
  fi
  local line status claimed_by
  # Read the claim from the backlog's own dev/TODO (the pointed-at clone, or ".").
  line="$(TASK_CLAIM_DIR="${TASK_CLAIM_DIR:-${TODO_QUEUE_DIR:-.}/dev/TODO}" bash "$repo_root/_session/task_claim.sh" read "$id" 2>/dev/null || true)"
  status="${line%%$'\t'*}"
  if [ "$line" = "$status" ]; then
    claimed_by=""
  else
    claimed_by="${line#*$'\t'}"
  fi
  if [ -z "$claimed_by" ]; then
    printf 'unclaimed\n'
    return 0
  fi
  local mine
  mine="$(bash "$repo_root/_session/task_claim.sh" claimant-id 2>/dev/null || true)"
  if [ "$claimed_by" = "$mine" ]; then
    printf 'mine\n'
    return 0
  fi
  local verdict
  verdict="$(bash "$repo_root/_session/task_claim.sh" reclaimable "$id" 2>/dev/null || true)"
  if [ "$verdict" = "reclaimable" ]; then
    printf 'reclaimable:%s\n' "$claimed_by"
  else
    printf 'peer:%s\n' "$claimed_by"
  fi
}

# Print the ISO date (YYYY-MM-DD) of the Monday that starts the current
# week. Same logic as _session/task_claim.sh's private _tc_current_monday
# (weekday-offset subtraction, not `date -d 'monday'`, which resolves to
# the NEXT Monday on any day that isn't itself Monday — a real bug caught
# by an independent PR #73 review, 2026-09-22). Respects SESSION_TODAY for
# testability, same hook as _tc_current_monday/iteration.sh.
function todo-current-monday() {
  local today="${SESSION_TODAY:-$(date +%F)}"
  python3 -c "
import datetime
d = datetime.date.fromisoformat('${today}')
print((d - datetime.timedelta(days=d.weekday())).isoformat())
"
}

# Repo root this lib was sourced from — callers rely on this for locating
# _session/task_claim.sh, dev/TODO/, etc. relative to the *sourcing* script,
# not the caller's own cwd.
TODO_LIB_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Read-only backlog scripts (list, next, query) default their repo root to the repo this SESSION acts on
# (`active-resolve`: the session record, never the profile pointer file; T20261214-100864, d100000031) instead of ".". When
# that is not the cwd repo they read its `origin/<default>` snapshot (`git archive`, so another session's uncommitted edits in
# that clone stay invisible; no origin ref = its working tree, said on stderr). An explicit TODO_QUEUE_DIR wins; no record or
# no other repo = ".". Mutating scripts (sweep, deps) do not use this.
# shellcheck source=../../_repos/active.sh
source "$TODO_LIB_REPO_ROOT/_repos/active.sh"
# todo-default-repo-dir — the repo CLONE a reader works from (explicit TODO_QUEUE_DIR, else the session's repo, else "."): for
# callers that need git, not a snapshot (todo-hub.sh).
function todo-default-repo-dir() {
  if [ -n "${TODO_QUEUE_DIR:-}" ]; then printf '%s\n' "$TODO_QUEUE_DIR"; return 0; fi
  active-queue-dir
}
function todo-default-queue-dir() {
  if [ -n "${TODO_QUEUE_DIR:-}" ]; then printf '%s\n' "$TODO_QUEUE_DIR"; return 0; fi
  local d snap
  d="$(todo-default-repo-dir)"
  if [ "$d" != "." ]; then
    if snap="$(active-snapshot "$d")"; then d="$snap"
    else printf 'repo: no origin/<default> snapshot of %s; reading its working tree\n' "$d" >&2; fi
  fi
  printf '%s\n' "$d"
}

# --repo <name|path> for the read-only verbs (T20261101-115518). The one matcher is
# `repo-resolve` (_repos/resolve.sh): registry name, alias, owner/name slug or a path.
# todo-repo-args splits "$@" into TODO_REPO_ARG (the value, or "") and TODO_ARGS (the
# rest, unchanged order). todo-repo-root resolves TODO_REPO_ARG to a repo root and sets
# TODO_QUEUE_DIR and TODO_QUEUE_DIR_EXPLICIT to it (an explicit root, so no "active repo"
# note and no cwd fallback). No --repo = nothing happens: the default (TODO_QUEUE_DIR,
# else the active-repo pointer, else ".") stays. Exit: 0 ok | 2 usage | repo-resolve's
# 3 (ambiguous: candidates on stderr) / 4 / 5 / 6.
TODO_REPO_ARG=""
TODO_ARGS=()
function todo-repo-args() {
  TODO_REPO_ARG=""; TODO_ARGS=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo)
        [ $# -ge 2 ] && [ -n "$2" ] || { printf 'usage: --repo needs a repo name or path\n' >&2; return 2; }
        TODO_REPO_ARG="$2"; shift 2 ;;
      --repo=*)
        TODO_REPO_ARG="${1#--repo=}"
        [ -n "$TODO_REPO_ARG" ] || { printf 'usage: --repo needs a repo name or path\n' >&2; return 2; }
        shift ;;
      *) TODO_ARGS+=("$1"); shift ;;
    esac
  done
}

# todo-resolve-repo <name|path> — repo-resolve, with the ambiguous candidates worded
# for a human on stderr. Prints the root on stdout; rc as above.
function todo-resolve-repo() {
  # shellcheck source=../../_repos/repos.sh
  source "$TODO_LIB_REPO_ROOT/_repos/repos.sh"
  local out rc=0
  out="$(repo-resolve --repo "$1")" || rc=$?
  if [ "$rc" -eq 3 ]; then
    printf 'repo: "%s" is ambiguous; pass a path or a longer name. Candidates (path, name, slug):\n%s\n' "$1" "$out" >&2
    return 3
  fi
  [ "$rc" -eq 0 ] || return "$rc"
  printf '%s\n' "$out"
}

function todo-repo-root() {
  [ -n "${TODO_REPO_ARG:-}" ] || return 0
  local out
  out="$(todo-resolve-repo "$TODO_REPO_ARG")" || return $?
  # shellcheck disable=SC2034 # read by the sourcing todo-list.sh / todo-next.sh
  TODO_QUEUE_DIR="$out"; TODO_QUEUE_DIR_EXPLICIT="$out"
}

# Normalised frontmatter `type:` (lowercase; quotes, trailing comment and CR
# stripped), matching what lint_tasks.py accepts.
function todo-task-type() {
  todo-fm-get "$1" type | tr -d '\r"'"'" | sed -E 's/^[[:space:]]+//; s/[[:space:]]*#.*$//; s/[[:space:]]+$//' | tr '[:upper:]' '[:lower:]'
}

# Effective autopilot tier of a task file: the frontmatter `tier:` (1..4), or 3
# when absent or invalid (lint_tasks.py rejects an invalid value; reading stays
# lenient so one bad file never stops selection).
function todo-tier() {
  local v
  v="$(todo-fm-get "$1" tier | tr -d '\r"'"'" | sed -E 's/[[:space:]]*#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//')"
  case "$v" in 1|2|3|4) printf '%s\n' "$v" ;; *) printf '3\n' ;; esac
}
