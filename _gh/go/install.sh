#!/usr/bin/env bash
# _gh/go/install.sh — build and install the ccxp-gh binary (T20261020-231370,
# stage 2). Hand-run; not in any call path. Nothing is committed as a binary.
#
# Usage:
#   bash _gh/go/install.sh [--dest FILE] [--link-dir DIR]
#
#   --dest FILE      install path (default ~/.local/bin/ccxp-gh)
#   --link-dir DIR   also create DIR/gh and DIR/git symlinks to the binary
#                    (argv[0] selects implicit mode); an existing symlink is
#                    repointed, an existing regular file is never overwritten
#
# Steps: `go build -ldflags '-s -w'` to a temp file beside the destination,
# self-test it (`version`, usage exit code 2), then an atomic mv. A failed
# build or self-test leaves any previously installed binary untouched; that
# self-test is the only protection against shipping a binary that cannot
# launch (there is no runtime fallback for one that exists but cannot start).
set -euo pipefail

# Global, not local: the EXIT trap runs after the function's locals are gone
# (and a RETURN trap does not fire when `set -e` aborts, e.g. a failed build).
_INSTALL_TMP=""
function install-cleanup() { [[ -n "$_INSTALL_TMP" ]] && rm -f "$_INSTALL_TMP"; return 0; }

function install-ccxp-gh() {
  local here dest="${HOME}/.local/bin/ccxp-gh" link_dir="" tmp
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dest) dest="${2:?--dest needs a path}"; shift 2 ;;
      --link-dir) link_dir="${2:?--link-dir needs a directory}"; shift 2 ;;
      *) echo "install.sh: unknown argument: $1" >&2; return 2 ;;
    esac
  done

  mkdir -p "$(dirname "$dest")"
  dest="$(cd "$(dirname "$dest")" && pwd)/$(basename "$dest")"   # absolute: links must not dangle
  if [[ -n "$link_dir" ]]; then
    # Refuse before building or linking anything: no half-installed state.
    local n
    for n in gh git; do
      if [[ -e "$link_dir/$n" && ! -L "$link_dir/$n" ]]; then
        echo "install.sh: $link_dir/$n is a regular file; move it aside first, then re-run" >&2
        return 1
      fi
      # Only repoint a link that already points at a ccxp-gh binary (or dangles):
      # never replace e.g. Homebrew's own gh link.
      if [[ -L "$link_dir/$n" && -e "$link_dir/$n" && "$(basename "$(readlink "$link_dir/$n")")" != ccxp-gh* ]]; then
        echo "install.sh: $link_dir/$n is a link to $(readlink "$link_dir/$n"), not ccxp-gh; remove it yourself first" >&2
        return 1
      fi
    done
  fi
  tmp="$(mktemp "$dest.tmp.XXXXXX")"
  _INSTALL_TMP="$tmp"
  trap install-cleanup EXIT
  (cd "$here" && go build -ldflags '-s -w' -o "$tmp" .)
  chmod 755 "$tmp"

  local out rc=0
  out="$("$tmp" version)" || { echo "install.sh: self-test failed: version" >&2; return 1; }
  [[ "$out" == ccxp-gh\ * ]] || { echo "install.sh: self-test failed: unexpected version output" >&2; return 1; }
  "$tmp" >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 2 ]] || { echo "install.sh: self-test failed: usage exit code $rc, want 2" >&2; return 1; }

  mv -f "$tmp" "$dest"
  echo "installed $dest ($out)"

  if [[ -n "$link_dir" ]]; then
    mkdir -p "$link_dir"
    local name target
    for name in gh git; do
      target="$link_dir/$name"
      ln -sfn "$dest" "$target"
      echo "linked $target -> $dest"
    done
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  install-ccxp-gh "$@"
fi
