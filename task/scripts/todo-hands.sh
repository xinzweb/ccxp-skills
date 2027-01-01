#!/usr/bin/env bash
# Facts for `/task hands` (T20270101-237186): what waits for the owner in the repo this session acts on.
# Read-only; it prints facts and decides nothing (task/verbs/hands.md says how to answer).
#
#   todo-hands.sh [--all] [--no-net] [--repo <name|path>]
#     --all     one table row per hand instead of the blocks
#     --no-net  do not ask GitHub for the state of named PRs (also TODO_HANDS_NO_NET=1)
#
# A raised hand is: a queued task with an external `depends_on:` entry (the HUD's `needs` in the queue cell,
# same function), a ledger thread in state waiting-on-you (the HUD's count in the WORK row) or an open Next
# item of the ledger (the HUD does not count those). The same matter in two places is one hand, joined by task id.
#
# The backlog is read as the HUD reads it, at origin/<default> of the repo (no fetch); TODO_QUEUE_DIR reads
# that folder as it is. The only network use is one GraphQL request for the named PRs.
set -euo pipefail

TODO_HANDS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The open set, the dependency counts and the library: shared with `/task one`.
# shellcheck source=./todo-one.sh
source "$TODO_HANDS_DIR/todo-one.sh"

# _hands-needs <root> — the ids the HUD counts as `needs`, by the HUD's own function.
function _hands-needs() (
  set +euo pipefail
  # shellcheck source=../../hud/scripts/hud-lib.sh
  . "$TODO_LIB_REPO_ROOT/hud/scripts/hud-lib.sh"
  sl-queue-needs-ids "$1"
)

# _hands-ledger <tmp> — this session's ledger into <tmp>/ledger.json (nothing without one) and the active
# decisions into <tmp>/decisions.json. Both are reads of ledger.sh.
function _hands-ledger() {
  local tmp="$1" sh="$TODO_LIB_REPO_ROOT/hud/scripts/ledger.sh" f
  f="$(bash "$sh" file 2>/dev/null || true)"
  if [ -n "$f" ] && [ -f "$f" ] && jq -e 'type == "object"' "$f" >/dev/null 2>&1; then
    bash "$sh" show --all > "$tmp/ledger.json" 2>/dev/null || rm -f "$tmp/ledger.json"
  fi
  bash "$sh" decision list --json > "$tmp/decisions.json" 2>/dev/null || rm -f "$tmp/decisions.json"
}

function todo-hands-main() {
  local explicit="${TODO_QUEUE_DIR:-}"
  todo-repo-args "$@" || return $?
  set -- ${TODO_ARGS[@]+"${TODO_ARGS[@]}"}
  local opts=()
  [ "${TODO_HANDS_NO_NET:-0}" != 1 ] || opts+=(--no-net)
  while [ $# -gt 0 ]; do
    case "$1" in
      --all|--no-net) opts+=("$1") ;;
      *) printf 'usage: todo-hands.sh [--all] [--no-net] [--repo <name|path>]\n' >&2; return 2 ;;
    esac
    shift
  done

  # the clone the session acts on (top), and the folder the backlog is read from (src)
  local repo top src ref="" label slug=""
  if [ -n "$TODO_REPO_ARG" ]; then todo-repo-root || return $?; repo="$TODO_QUEUE_DIR"; explicit=""
  else repo="$(todo-default-repo-dir)"; fi
  top="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || top="$(cd "$repo" && pwd)"
  if [ -n "$explicit" ]; then src="$explicit"; label="$explicit"
  elif src="$(active-snapshot "$top" 2>/dev/null)"; then
    ref="$(active-default-ref "$top")"; label="$(active-snapshot-label "$src")"
  else src="$top"; label="$top (working tree: no origin/<default> backlog)"; fi
  # a GitHub origin only: PR numbers of another host's repo are not looked up on github.com
  slug="$(remote-github-slug "$(git -C "$top" remote get-url origin 2>/dev/null || true)" 2>/dev/null || true)"

  local tmp; tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'; trap - RETURN" RETURN
  : > "$tmp/open"; : > "$tmp/counts"; : > "$tmp/needs"; : > "$tmp/external"; : > "$tmp/journal"
  if [ -d "$src/dev/TODO" ]; then _one-open "$src" "$tmp"; _one-graph "$tmp"; fi

  # queued hands, and open tasks that wait the same way but have no row in queue.md (the HUD misses those)
  local has_queue=0 pos id f e
  if [ -f "$src/dev/TODO/queue.md" ]; then
    has_queue=1
    _hands-needs "$src" > "$tmp/needs"
    while IFS= read -r id; do
      for f in "$src/dev/TODO/$id"-*.md; do
        [ -f "$f" ] || continue
        while IFS= read -r e; do printf '%s\t%s\n' "$id" "$e" >> "$tmp/external"; done < <(todo-external "$f")
        break
      done
    done < <(awk '!s[$0]++' "$tmp/needs")
    while IFS=$'\t' read -r pos id f; do
      [ "$pos" = "+" ] || continue
      while IFS= read -r e; do printf '%s\t%s\n' "$id" "$e" >> "$tmp/external"; done < <(todo-external "$f")
    done < "$tmp/open"
  fi

  if [ -n "$ref" ]; then git -C "$top" ls-tree -r --name-only "$ref" -- dev/JOURNAL > "$tmp/journal" 2>/dev/null || true
  elif [ -d "$src/dev/JOURNAL" ]; then find "$src/dev/JOURNAL" -type f -name '*.md' > "$tmp/journal"; fi
  _hands-ledger "$tmp"

  python3 "$TODO_HANDS_DIR/hands.py" --facts "$tmp" --src "$src" --top "$top" --label "$label" --slug "$slug" \
    --has-queue "$has_queue" --today "${SESSION_TODAY:-$(date +%F)}" \
    --registry "${CCXP_PROFILE_DIR:-}/ccxp-repos.json" ${opts[@]+"${opts[@]}"}
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  todo-hands-main "$@"
fi
