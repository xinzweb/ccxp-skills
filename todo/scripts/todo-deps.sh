#!/usr/bin/env bash
# todo-deps.sh — dependency helpers over dev/TODO (epic E3, T20261125-264487).
#
#   todo-deps.sh dependants T<id> [--dir DIR]     tasks that depend on T<id>
#                                                 (derived from depends_on; a legacy
#                                                 blocks: line is read with a warning)
#   todo-deps.sh migrate [--dry-run] [--prune-missing] [--dir DIR]...
#                                                 rewrite each `blocks: [X]` on task A
#                                                 into A's id in X's depends_on, then
#                                                 remove the blocks: key; also converts each
#                                                 `status: Blocked by ...` into a real status
#                                                 (Design if a `## Design` section exists, else
#                                                 Open; notes kept) plus depends_on (task ids) and
#                                                 needs (person:/ext: forms). Unknown ids, free
#                                                 text, cycles are reported and left alone. A legacy
#                                                 plain `blocked-by:` key moves into depends_on too.
#                                                 --dry-run reports and writes nothing. A blocks
#                                                 entry with no task file, or a free-text blocks
#                                                 line, is kept and warned about; --prune-missing
#                                                 removes it, printing every removed line.
#
#   todo-deps.sh chain T<id> [--json] [--dir DIR]
#                                                 the derived dependency chain of T<id>: one
#                                                 line per path, `T<goal>[status] <- T<dep>[status] <- ...`,
#                                                 each node with its status and claimant (a leaf held by a
#                                                 live peer reads "in progress by peer <who>"). A cycle is
#                                                 named (`<- T<x> (cycle)`) instead of looped, depth is
#                                                 capped at 10 (`(depth cap 10)`), and the last line names
#                                                 the first open leaf (first leaf in dependency order).
#                                                 Only open tasks (a file in DIR) are walked; ids with no
#                                                 file are done and omitted. Legacy `Blocked by` is read
#                                                 through the same compat reader. Read-only.
#   todo-deps.sh leaf T<id> [--exclude T<a>,T<b>] [--dir DIR]
#                                                 the dependency auto-pick and /autopilot work for T<id>: the
#                                                 first open leaf of its chain that is free (not excluded, not
#                                                 Done/Parked, not gated by `needs:` or a typed wait, not held
#                                                 by a live peer). A task with no open dependencies prints itself.
#                                                 Exit 1 and prints nothing when every leaf is unavailable (or
#                                                 the chain is a cycle or past the depth cap): the caller moves
#                                                 on, nothing is written. Read-only.
#   todo-deps.sh external [T<id>] [--dir DIR]     the external conditions open tasks wait on (non-task-id
#                                                 `depends_on` entries, legacy `needs:` items), one
#                                                 `T<id><TAB><entry>` per line; with T<id>, only that task.
#                                                 Names the tasks the auto-pick gate skips so /drive can chase
#                                                 them (T20261211-203504). Read-only.
#   todo-deps.sh tree [--json] [--dir DIR]        every task that has open dependencies, one line each:
#                                                 `T<id>[status] <- T<dep>, T<dep>`. Read-only.
#   --json (chain, tree)                          machine output for the HUD.
#
# --dir (repeatable; default ${TODO_QUEUE_DIR:-.}/dev/TODO, plus dev/PARKING for
# migrate when it exists). Never run migrate on a repo's real task files except
# through that repo's own migration task.
set -euo pipefail

TODO_DEPS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_lib.sh
source "$TODO_DEPS_DIR/_lib.sh"

TODO_CHAIN_MAX_DEPTH=10

# Task file for an id inside a dir ('' when none).
function _todo-chain-file() {
  compgen -G "$2/${1}-*.md" | head -1 || true
}

# Open dependencies of an id: its deps (compat reader) that still have a file in dir.
function _todo-chain-open-deps() {
  local f d
  f="$(_todo-chain-file "$1" "$2")"
  [ -n "$f" ] || return 0
  for d in $(todo-deps "$f"); do
    [ -n "$(_todo-chain-file "$d" "$2")" ] && printf '%s\n' "$d"
  done
  return 0
}

# One node as "status<TAB>claim"; claim is '' | mine | peer:<who> | stale:<who>.
function _todo-chain-node() {
  local f st cl hit
  # Per-run cache (a temp file: callers run this inside $(...) subshells).
  if [ -n "${TODO_CHAIN_CACHE:-}" ]; then
    hit="$(grep -m1 "^$1"$'\t' "$TODO_CHAIN_CACHE" || true)"
    if [ -n "$hit" ]; then printf '%s\n' "${hit#*$'\t'}"; return 0; fi
  fi
  f="$(_todo-chain-file "$1" "$2")"
  st="$(todo-fm-get "$f" status | sed 's/[[:space:]]*#.*$//; s/[[:space:]]*$//')"
  cl="$(TASK_CLAIM_DIR="$2" todo-claim-state "$1")"
  case "$cl" in
    unclaimed) cl="" ;;
    reclaimable:*) cl="stale:${cl#reclaimable:}" ;;
  esac
  printf '%s\t%s\n' "$st" "$cl"
  if [ -n "${TODO_CHAIN_CACHE:-}" ]; then printf '%s\t%s\t%s\n' "$1" "$st" "$cl" >> "$TODO_CHAIN_CACHE"; fi
}

# Depth-first walk; one record per path: "<ids joined by space>\t<leaf|cycle|cap>".
# For `cycle` the last id repeats an earlier one. $3 = path so far, $4 = depth of $1.
function _todo-chain-walk() {
  local id="$1" dir="$2" path="$3" depth="$4" deps d
  path="${path:+$path }$id"
  deps="$(_todo-chain-open-deps "$id" "$dir")"
  if [ -z "$deps" ]; then
    printf '%s\tleaf\n' "$path"; return 0
  fi
  if [ "$depth" -ge "$TODO_CHAIN_MAX_DEPTH" ]; then
    printf '%s\tcap\n' "$path"; return 0
  fi
  for d in $deps; do
    case " $path " in
      *" $d "*) printf '%s %s\tcycle\n' "$path" "$d" ;;
      *) _todo-chain-walk "$d" "$dir" "$path" $((depth + 1)) ;;
    esac
  done
}

function _todo-chain-label() { # id dir -> T..[status, claim note]
  local st cl note="" line
  line="$(_todo-chain-node "$1" "$2")"
  st="${line%%$'\t'*}"; cl="${line#*$'\t'}"
  case "$cl" in
    peer:*) note=", in progress by peer ${cl#peer:}" ;;
    stale:*) note=", stale claim ${cl#stale:}" ;;
    mine) note=", claimed by this session" ;;
  esac
  printf '%s[%s%s]' "$1" "$st" "$note"
}

function todo-deps-chain() {
  local rc=0
  TODO_CHAIN_CACHE="$(mktemp)"
  _todo-deps-chain-run "$@" || rc=$?
  rm -f "$TODO_CHAIN_CACHE"; TODO_CHAIN_CACHE=""
  return "$rc"
}

function _todo-deps-chain-run() {
  local goal="$1" dir="$2" json="$3" ids kind id first="" line="" n last=""
  [ -n "$(_todo-chain-file "$goal" "$dir")" ] || { echo "todo-deps.sh: no open task $goal in $dir" >&2; return 1; }
  local recs
  recs="$(_todo-chain-walk "$goal" "$dir" "" 0)"
  if [ "$json" = 1 ]; then
    command -v jq >/dev/null || { echo "todo-deps.sh: --json needs jq" >&2; return 2; }
    local paths="" node nodes
    while IFS=$'\t' read -r ids kind; do
      nodes=""
      for id in $ids; do
        node="$(_todo-chain-node "$id" "$dir")"
        nodes="$nodes$(jq -nc --arg id "$id" --arg s "${node%%$'\t'*}" --arg c "${node#*$'\t'}" '{id:$id,status:$s,claim:$c}')"$'\n'
      done
      paths="$paths$(printf '%s' "$nodes" | jq -sc --arg k "$kind" '{end:$k,nodes:.}')"$'\n'
    done <<< "$recs"
    printf '%s' "$paths" | jq -sc --arg goal "$goal" --argjson max "$TODO_CHAIN_MAX_DEPTH" '
      ([.[] | select(.end=="leaf")][0].nodes // [] | last // null) as $leaf
      | {goal:$goal, max_depth:$max, paths:., cycle:(any(.[]; .end=="cycle")),
         depth_capped:(any(.[]; .end=="cap")), first_open_leaf:$leaf}'
    return 0
  fi
  while IFS=$'\t' read -r ids kind; do
    line=""; last=""
    case "$kind" in
      cycle) line="$(_todo-chain-render-cycle "$ids" "$dir")" ;;
      *)
        for id in $ids; do
          n="${line:+$line <- }"
          line="$n$(_todo-chain-label "$id" "$dir")"
          last="$id"
        done
        if [ "$kind" = cap ]; then line="$line ... (depth cap $TODO_CHAIN_MAX_DEPTH)"
        elif [ -z "$first" ]; then first="$last"; fi ;;
    esac
    printf '%s\n' "$line"
  done <<< "$recs"
  if [ -n "$first" ]; then
    printf 'first open leaf: %s\n' "$(_todo-chain-label "$first" "$dir")"
  else
    printf 'first open leaf: none (cycle or depth cap)\n'
  fi
}

# A cycle path "A B C A": labels for the distinct nodes, then the repeated id marked.
function _todo-chain-render-cycle() {
  local ids="$1" dir="$2" id out="" seen=" "
  for id in $ids; do
    case "$seen" in
      *" $id "*) out="$out <- $id (cycle)" ;;
      *) out="${out:+$out <- }$(_todo-chain-label "$id" "$dir")"; seen="$seen$id " ;;
    esac
  done
  printf '%s' "$out"
}

# First free open leaf of <goal>'s chain (see the usage header). $3 = comma list of excluded ids.
function todo-deps-leaf() {
  local goal="$1" dir="$2" excl=",${3:-}," rc=1
  [ -n "$(_todo-chain-file "$goal" "$dir")" ] || { echo "todo-deps.sh: no open task $goal in $dir" >&2; return 1; }
  TODO_CHAIN_CACHE="$(mktemp)"
  _todo-deps-leaf-run "$goal" "$dir" "$excl" && rc=0
  rm -f "$TODO_CHAIN_CACHE"; TODO_CHAIN_CACHE=""
  return "$rc"
}

function _todo-deps-leaf-run() {
  local goal="$1" dir="$2" excl="$3" ids kind last node st cl f
  if [ -z "$(_todo-chain-open-deps "$goal" "$dir")" ]; then printf '%s\n' "$goal"; return 0; fi
  while IFS=$'\t' read -r ids kind; do
    [ "$kind" = leaf ] || continue
    last="${ids##* }"
    case "$excl" in *",$last,"*) continue ;; esac
    node="$(_todo-chain-node "$last" "$dir")"
    st="${node%%$'\t'*}"; cl="${node#*$'\t'}"
    case "$st" in Done*|Revisit*|Parked*) continue ;; esac
    f="$(_todo-chain-file "$last" "$dir")"
    todo-gated "$st" "$f" && continue
    [ "$(todo-task-type "$f")" = "event" ] && continue
    case "$cl" in peer:*) continue ;; esac
    printf '%s\n' "$last"; return 0
  done <<< "$(_todo-chain-walk "$goal" "$dir" "" 0)"
  return 1
}

function todo-deps-tree() {
  local dir="$1" json="$2" f id deps st rows="" d line
  for f in "$dir"/T*.md; do
    [ -f "$f" ] || continue
    id="$(basename "$f")"; id="${id:0:16}"
    deps="$(_todo-chain-open-deps "$id" "$dir" | tr '\n' ' ')"
    [ -n "${deps// /}" ] || continue
    st="$(todo-fm-get "$f" status | sed 's/[[:space:]]*#.*$//; s/[[:space:]]*$//')"
    if [ "$json" = 1 ]; then
      command -v jq >/dev/null || { echo "todo-deps.sh: --json needs jq" >&2; return 2; }
      rows="$rows$(jq -nc --arg id "$id" --arg s "$st" --arg d "$deps" '{id:$id,status:$s,open_deps:($d|split(" ")|map(select(.!="")))}')"$'\n'
    else
      line=""
      for d in $deps; do line="${line:+$line, }$d"; done
      printf '%s[%s] <- %s\n' "$id" "$st" "$line"
    fi
  done
  if [ "$json" = 1 ]; then printf '%s' "$rows" | jq -sc '.'; fi
  return 0
}

# External conditions open tasks wait on: `T<id><TAB><entry>` per line (one task when an id is given).
function todo-deps-external() {
  local dir="$1" only="$2" f id e
  for f in "$dir"/T*.md; do
    [ -f "$f" ] || continue
    id="$(basename "$f")"; id="${id%%-[a-z]*}"
    [ -z "$only" ] || [ "$only" = "$id" ] || continue
    while IFS= read -r e; do
      [ -n "$e" ] && printf '%s\t%s\n' "$id" "$e"
    done <<< "$(todo-external "$f")"
  done
  return 0
}

function todo-deps-main() {
  local cmd="${1:-}"; shift || true
  local root="${TODO_QUEUE_DIR:-.}" dirs=() dry=() id="" json=0 excl=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --dir) dirs+=("$2"); shift 2 ;;
      --dry-run) dry+=(--dry-run); shift ;;
      --prune-missing) dry+=(--prune-missing); shift ;;
      --json) json=1; shift ;;
      --exclude) [ $# -ge 2 ] || { echo "todo-deps.sh: --exclude needs a comma list of task ids" >&2; return 2; }; excl="$2"; shift 2 ;;
      -*) echo "todo-deps.sh: unknown flag $1" >&2; return 2 ;;
      *) id="$1"; shift ;;
    esac
  done
  case "$cmd" in
    dependants)
      [ -n "$id" ] || { echo "usage: todo-deps.sh dependants T<id> [--dir DIR]" >&2; return 2; }
      [ "${#dirs[@]}" -gt 0 ] || dirs=("$root/dev/TODO")
      todo-dependants "$id" "${dirs[0]}"
      ;;
    chain)
      [ -n "$id" ] || { echo "usage: todo-deps.sh chain T<id> [--json] [--dir DIR]" >&2; return 2; }
      [ "${#dirs[@]}" -gt 0 ] || dirs=("$root/dev/TODO")
      todo-deps-chain "$id" "${dirs[0]}" "$json"
      ;;
    leaf)
      [ -n "$id" ] || { echo "usage: todo-deps.sh leaf T<id> [--exclude T<a>,T<b>] [--dir DIR]" >&2; return 2; }
      [ "${#dirs[@]}" -gt 0 ] || dirs=("$root/dev/TODO")
      todo-deps-leaf "$id" "${dirs[0]}" "$excl"
      ;;
    external)
      [ "${#dirs[@]}" -gt 0 ] || dirs=("$root/dev/TODO")
      todo-deps-external "${dirs[0]}" "$id"
      ;;
    tree)
      [ "${#dirs[@]}" -gt 0 ] || dirs=("$root/dev/TODO")
      todo-deps-tree "${dirs[0]}" "$json"
      ;;
    migrate)
      if [ "${#dirs[@]}" -eq 0 ]; then
        dirs=("$root/dev/TODO")
        [ -d "$root/dev/PARKING" ] && dirs+=("$root/dev/PARKING")
      fi
      python3 -I "$TODO_DEPS_DIR/todo_deps_migrate.py" "${dry[@]+"${dry[@]}"}" "${dirs[@]}"
      ;;
    *) echo "usage: todo-deps.sh {dependants|chain|leaf|external|tree|migrate} ..." >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  todo-deps-main "$@"
fi
