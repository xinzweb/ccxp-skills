#!/usr/bin/env bash
# _gh/shims/install.sh <bin-dir> — render the gh and git PATH shims from the
# templates next to this file into <bin-dir>, pointing at this checkout's
# _gh/gh.sh and _gh/git.sh. An existing shim is kept as <name>.bak-<stamp>.
# Manual owner step: nothing in the repo runs it (T20261211-329948).
set -euo pipefail

install_shims() {
  local dir="${1:?usage: install.sh <bin-dir>}" here root name stamp
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  root="$(cd "$here/.." && pwd)"
  mkdir -p "$dir"
  stamp="$(date +%Y%m%d-%H%M%S)"
  for name in git gh; do
    [[ -e "$dir/$name" ]] && cp -p "$dir/$name" "$dir/$name.bak-$stamp"
    sed -e "s|@CCXP_GIT@|$root/git.sh|" -e "s|@CCXP_GH@|$root/gh.sh|" \
      "$here/$name.tmpl" > "$dir/$name"
    chmod +x "$dir/$name"
  done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  install_shims "$@"
fi
