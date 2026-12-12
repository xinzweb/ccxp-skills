#!/usr/bin/env bash
# hub-lint.sh — warn-only lint of a hub repo's dev/HUB.md (T20261212-183657).
#
#   hub-lint.sh [--hub <path>] [--tasks]
#     --hub <path>  hub repo working tree (default: the current git toplevel)
#     --tasks       also flag pins whose task is not open, via `todo-hub.sh --worktree --json`
#                   (needs the repo registry and member clones, so a local check, not a CI one)
#
# Structural checks, no network: every pin line parses, names a `## Members` entry (repo name or
# owner/repo) and is not a duplicate. Findings print as `warning: ...`, or `::warning file=dev/HUB.md::...`
# under GITHUB_ACTIONS. Always exits 0 on a readable file (the hub takes PRs from anybody, so this only
# warns); exit 2 for usage or a missing dev/HUB.md. bash 3.2 safe; sourceable.
set -euo pipefail

HUBLINT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./todo-hub.sh
source "$HUBLINT_DIR/todo-hub.sh"

function hub-lint-say() {
  if [ "${GITHUB_ACTIONS:-}" = true ]; then printf '::warning file=dev/HUB.md::%s\n' "$1"; else printf 'warning: %s\n' "$1"; fi
}

function hub-lint-main() {
  local hub_arg="" tasks=0 hub file kind a b c members="|" seen="|" key repo lc n=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --hub) [ $# -ge 2 ] || { printf 'usage: --hub needs a path\n' >&2; return 2; }; hub_arg="$2"; shift ;;
      --tasks) tasks=1 ;;
      *) printf 'usage: hub-lint.sh [--hub <path>] [--tasks]\n' >&2; return 2 ;;
    esac
    shift
  done
  hub="$hub_arg"; [ -n "$hub" ] || hub="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  file="$hub/dev/HUB.md"
  [ -f "$file" ] || { printf 'hub-lint: no dev/HUB.md in %s\n' "$hub" >&2; return 2; }
  while IFS=$'\t' read -r kind a _; do
    lc="$(printf '%s' "$a" | tr '[:upper:]' '[:lower:]')"
    case "$kind" in
      M) members="$members$lc|${lc##*/}|" ;;
      W) hub-lint-say "${a#dev/HUB.md:}" ; n=$((n + 1)) ;;
    esac
  done < <(hub-parse "$file")
  while IFS=$'\t' read -r kind repo a _; do
    [ "$kind" = P ] || continue
    lc="$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')"
    case "$members" in
      *"|$lc|"*|*"|${lc##*/}|"*) ;;
      *) hub-lint-say "pin $repo:$a: $repo is not listed under ## Members"; n=$((n + 1)) ;;
    esac
    key="${lc##*/}:$a"
    case "$seen" in *"|$key|"*) hub-lint-say "pin $repo:$a: duplicate of an earlier pin"; n=$((n + 1)) ;; esac
    seen="$seen$key|"
  done < <(hub-parse "$file")
  if [ "$tasks" -eq 1 ]; then
    bash "$HUBLINT_DIR/todo-hub.sh" --hub "$hub" --worktree --json 2>/dev/null \
      | jq -r '.warnings[]? | select(contains("not an open task") or contains("pin skipped"))' 2>/dev/null \
      | while IFS= read -r a; do hub-lint-say "$a"; done || true
  fi
  [ "$n" -gt 0 ] || printf 'hub-lint: dev/HUB.md structure ok\n'
  return 0
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  hub-lint-main "$@"
fi
