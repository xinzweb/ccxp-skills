#!/usr/bin/env bash
# _worktree/self-isolate.sh — one worktree per task/PR for skills that write to a
# repo (T20261020-260751). Skills call it so isolation does not depend on the
# dispatcher remembering `isolation: "worktree"`.
#
# Usage (also sourceable):
#   self-isolate.sh isolated [--no-isolate]  exit 0 = already isolated or opted out (skip acquire), 1 = acquire
#   self-isolate.sh acquire <id> <slug>      print the worktree path (idempotent); non-zero on any git failure
#   self-isolate.sh release <path>           remove the worktree; no-op when already gone
#
# Path: <repo-root>/.claude/worktrees/t<id>-<slug> (same name T20261211-255564 adopts).
# Env: WS_NO_ISOLATE=1 or DRIVE_NO_ISOLATE=1 opts out (interactive, or a caller that
# already owns an isolated clone such as /autopilot's dispatch clone).
# Never falls back to the ambient clone: a failed acquire is an error, not a skip.

function ws_already_isolated() {
  local a
  for a in "$@"; do [[ "$a" == "--no-isolate" ]] && return 0; done
  [[ "${WS_NO_ISOLATE:-}" == "1" || "${DRIVE_NO_ISOLATE:-}" == "1" ]] && return 0
  local gd cd
  gd="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" || return 1
  cd="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  # A linked worktree has its own git-dir under <common>/worktrees/<name>.
  [[ "$gd" != "$cd" ]]
}

function _ws_main_root() {
  # Root of the main checkout even when called from inside a linked worktree.
  local cd
  cd="$(git rev-parse --path-format=absolute --git-common-dir)" || return 1
  dirname "$cd"
}

function ws_acquire() {
  local id="${1:-}" slug="${2:-}"
  if [[ -z "$id" || -z "$slug" || ! "$id$slug" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "ws_acquire: usage: acquire <id> <filesystem-safe-slug>" >&2; return 2
  fi
  local root branch path
  root="$(_ws_main_root)" || { echo "ws_acquire: not a git repository" >&2; return 1; }
  branch="t${id,,}-${slug}"; path="$root/.claude/worktrees/$branch"
  if git -C "$root" worktree list --porcelain | grep -Fxq "worktree $path"; then
    echo "$path"; return 0
  fi
  [[ -e "$path" ]] && { echo "ws_acquire: $path exists and is not a registered worktree" >&2; return 1; }
  git -C "$root" remote get-url origin >/dev/null 2>&1 \
    || { echo "ws_acquire: no origin remote; use --no-isolate" >&2; return 3; }
  local base
  base="$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
  git -C "$root" fetch -q origin "${base#origin/}" >&2 || { echo "ws_acquire: fetch failed" >&2; return 1; }
  git -C "$root" worktree add -q "$path" -b "$branch" "$base" >&2 \
    || { echo "ws_acquire: worktree add failed (branch $branch may already exist)" >&2; return 1; }
  echo "ws_acquire: created" >&2   # callers release a verdict-refused worktree only when this run created it
  echo "$path"
}

function ws_release() {
  local path="${1:-}"
  [[ -n "$path" ]] || { echo "ws_release: usage: release <path>" >&2; return 2; }
  # Run from the worktree's main repo; the caller may be standing inside the path.
  local root common
  if common="$(git -C "$path" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    root="$(dirname "$common")"
  else
    root="$(_ws_main_root 2>/dev/null)" || return 0
  fi
  if git -C "$root" worktree list --porcelain | grep -Fxq "worktree $path"; then
    git -C "$root" worktree remove --force "$path" >&2 || return 1
  fi
  git -C "$root" worktree prune
}

function ws_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    isolated) ws_already_isolated "$@" ;;
    acquire) ws_acquire "$@" ;;
    release) ws_release "$@" ;;
    *) echo "usage: self-isolate.sh isolated | acquire <id> <slug> | release <path>" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  ws_main "$@"
fi
