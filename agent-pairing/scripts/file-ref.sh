#!/usr/bin/env bash
# file-ref.sh -- print the FULL reference for a file the owner will read (T20261219-160174).
#
#   file-ref.sh <path|bare-name> [--line N]
#
# - Merged into origin's default branch and unmodified locally: the GitHub URL
#   https://github.com/<owner>/<repo>/blob/<default>/<path>[#L<n>] (never sha-pinned).
# - Anything else (untracked, modified, deleted locally, unmerged branch, /tmp clone,
#   non-GitHub origin, outside any repo): the absolute path from "/" ([:<n>] when --line).
# - Never prints a bare name, a relative path or a ~ path.
# Exit: 0 printed, 1 unresolvable input (missing file, bare name with 0 or several matches), 2 usage.
# A file deleted locally but present on origin's default branch still prints its absolute path.
# Details: agent-pairing/file-references.md

function fr-abs() {
  local p="$1" dir base
  # shellcheck disable=SC2088 # literal tilde match is intended
  [[ "$p" == "~" || "$p" == "~/"* ]] && p="$HOME${p#\~}"
  [[ "$p" == /* ]] || p="$PWD/$p"
  dir="$(dirname "$p")"; base="$(basename "$p")"
  [[ -d "$dir" ]] || return 1
  printf '%s/%s\n' "$(cd "$dir" && pwd -P)" "$base" | sed 's#^//#/#'
}

# A bare name (no slash) that is not a file here: the one tracked or untracked file of that name.
function fr-bare() {
  local name="$1" hits n
  local top; top="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "file-ref: '$name' is not a file here" >&2; return 1; }
  hits="$(git -C "$top" ls-files -co --exclude-standard 2>/dev/null | awk -F/ -v n="$name" '$NF==n')" || true
  n="$(printf '%s' "$hits" | grep -c . || true)"
  [[ "$n" == 1 ]] || { echo "file-ref: '$name' matches $n files" >&2; return 1; }
  fr-abs "$top/$hits"
}

function fr-github-slug() {
  local url="$1"
  url="${url%/}"
  [[ "$url" =~ ^(https://([^@/]+@)?|ssh://git@|git@)github\.com(:[0-9]+)?[:/]([^/]+)/([^/]+)$ ]] || return 1
  printf '%s/%s\n' "${BASH_REMATCH[4]}" "${BASH_REMATCH[5]%.git}"
}

# Percent-encode a repo path for a URL (keeps / and the unreserved set).
function fr-encode() {
  local LC_ALL=C s="$1" out="" c i   # byte-wise: UTF-8 names encode per byte
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in [A-Za-z0-9/._~-]) out+="$c" ;; *) out+="$(printf '%%%02X' "'$c")" ;; esac
  done
  printf '%s\n' "$out"
}

function fr-default-branch() {
  local ref
  ref="$(git symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null)" || {
    git remote set-head origin -a >/dev/null 2>&1 || true
    ref="$(git symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null)" || return 1
  }
  printf '%s\n' "${ref#refs/remotes/origin/}"
}

function file-ref() {
  local in="" line="" has_line=0 abs dir top rel url slug def
  while (($#)); do
    case "$1" in
      --line) [[ $# -ge 2 ]] || { echo "usage: file-ref.sh <path|bare-name> [--line N]" >&2; return 2; }
        line="$2"; has_line=1; shift 2 ;;
      -*) echo "usage: file-ref.sh <path|bare-name> [--line N]" >&2; return 2 ;;
      *) [[ -z "$in" ]] || { echo "file-ref: one path at a time" >&2; return 2; }
        in="$1"; shift ;;
    esac
  done
  [[ -n "$in" ]] || { echo "usage: file-ref.sh <path|bare-name> [--line N]" >&2; return 2; }
  [[ "$has_line" == 0 || "$line" =~ ^[0-9]+$ ]] || { echo "file-ref: --line needs a number" >&2; return 2; }

  if [[ "$in" != */* && "$in" != "~" && ! -e "$in" ]]; then abs="$(fr-bare "$in")" || return 1
  else abs="$(fr-abs "$in")" || { echo "file-ref: cannot resolve '$in'" >&2; return 1; }
  fi

  local suffix="" anchor=""
  [[ -z "$line" ]] || { suffix=":$line"; anchor="#L$line"; }

  dir="$abs"; while [[ ! -d "$dir" ]]; do dir="$(dirname "$dir")"; done
  if top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" && [[ "$abs" == "$top"/* ]]; then
    rel="${abs#"$top"/}"
    if url="$(git -C "$top" config --get remote.origin.url 2>/dev/null)" && slug="$(fr-github-slug "$url")"; then
      GIT_TERMINAL_PROMPT=0 git -C "$top" fetch -q origin 2>/dev/null || echo "file-ref: fetch failed, using cached origin" >&2
      if def="$(cd "$top" && fr-default-branch)" \
        && git -C "$top" cat-file -e "origin/$def:$rel" 2>/dev/null \
        && [[ -f "$abs" ]] && git -C "$top" diff --quiet "origin/$def" -- "$rel" 2>/dev/null; then
        printf 'https://github.com/%s/blob/%s/%s%s\n' "$slug" "$def" "$(fr-encode "$rel")" "$anchor"; return 0
      fi
    fi
  fi
  if [[ ! -e "$abs" ]]; then
    # only a file that exists on origin's default branch (deleted locally) may print without existing
    if [[ -z "${rel:-}" || -z "${def:-}" ]] || ! git -C "$top" cat-file -e "origin/$def:$rel" 2>/dev/null; then
      echo "file-ref: no such file '$abs'" >&2; return 1
    fi
  fi
  printf '%s%s\n' "$abs" "$suffix"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  file-ref "$@"
fi
