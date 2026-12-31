#!/usr/bin/env bash
# _files/keep-copy.sh — keep what the user has before a script writes over it (T20261230-172672).
# Sourceable; defines functions only.
#
#   keep-copy.sh [--secret] <path>   copy a file or folder to <path>.bak-YYYYmmdd-HHMMSS[-n] and print the
#                                    copy's path; prints nothing when <path> is not there.
#     --secret                       a file only: the copy gets mode 600 and is git-ignored
#   keep-copy.sh target <path>       print the file a symlink ends at: a write there keeps the link
#
# Exit: 0 ok, 1 no copy could be kept (the caller must not write), 2 usage.

# link-target <path>: <path> itself when it is no link.
function link-target() {
  local path="$1" to hops=0
  while [ -L "$path" ]; do
    hops=$((hops + 1))
    [ "$hops" -le 40 ] || { echo "keep-copy: too many links: $1" >&2; return 1; }
    to="$(readlink "$path")" || return 1
    case "$to" in /*) path="$to" ;; *) path="$(dirname "$path")/$to" ;; esac
  done
  printf '%s\n' "$path"
}

# link-mode <path> <new file>: where <path> is a link, give <new file> the target's mode, so the write keeps it.
function link-mode() {
  [ -L "$1" ] && [ -e "$1" ] || return 0
  local mode
  mode="$(stat -L -c %a "$1" 2>/dev/null || stat -L -f %Lp "$1")" || return 1
  chmod "$mode" "$2"
}

# keep-copy-ignore <copy path>: git must not offer it for a commit. Nothing to do outside a work tree.
# .git/info/exclude first: no checkout or stash takes it back. An earlier `!` pattern in a
# .gitignore beats it; only the last line of the .gitignore beside the file beats that one
# (git does not read a linked .gitignore).
function keep-copy-ignore() {
  local dir name file exclude
  dir="$(dirname "$1")"
  name="$(basename "$1")"
  command -v git >/dev/null 2>&1 || return 0
  [ "$(git -C "$dir" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || return 0
  git -C "$dir" check-ignore -q --no-index -- "$name" && return 0
  exclude="$(git -C "$dir" rev-parse --git-path info/exclude)" || return 1
  case "$exclude" in /*) ;; *) exclude="$dir/$exclude" ;; esac
  mkdir -p "$(dirname "$exclude")" || return 1
  for file in "$exclude" "$dir/.gitignore"; do
    if [ "$file" != "$exclude" ] && [ -L "$file" ]; then break; fi
    [ ! -s "$file" ] || [ -z "$(tail -c1 "$file")" ] || printf '\n' >>"$file" || return 1
    printf '%s\n' "${name%.bak-*}.bak-*" >>"$file" || return 1
    git -C "$dir" check-ignore -q --no-index -- "$name" && return 0
  done
  return 1
}

function keep-copy() {
  local secret="" src base copy n=0
  if [ "${1:-}" = --secret ]; then secret=1; shift; fi
  src="${1%/}"
  [ -e "$src" ] || return 0
  base="$src.bak-$(date +%Y%m%d-%H%M%S)" || return 1
  copy="$base"
  while [ -e "$copy" ] || [ -L "$copy" ]; do n=$((n + 1)); copy="$base-$n"; done
  if [ -n "$secret" ]; then
    keep-copy-ignore "$copy" || { echo "keep-copy: $copy cannot be git-ignored, so no copy was made" >&2; return 1; }
    ( umask 077; cp "$src" "$copy" ) && chmod 600 "$copy" || return 1
  else
    cp -pRL "$src" "$copy" || return 1
  fi
  printf '%s\n' "$copy"
}

if [ "${BASH_SOURCE[0]:-}" = "${0}" ]; then
  case "${1:-}" in
    target) [ $# -eq 2 ] || { echo "usage: keep-copy.sh target <path>" >&2; exit 2; }; link-target "$2" ;;
    --secret) [ $# -eq 2 ] || { echo "usage: keep-copy.sh [--secret] <path>" >&2; exit 2; }; keep-copy "$@" ;;
    ''|-*) echo "usage: keep-copy.sh [--secret] <path> | target <path>" >&2; exit 2 ;;
    *) [ $# -eq 1 ] || { echo "usage: keep-copy.sh [--secret] <path>" >&2; exit 2; }; keep-copy "$1" ;;
  esac
fi
