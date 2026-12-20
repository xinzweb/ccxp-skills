#!/usr/bin/env bash
# notice.sh — the single source of the deprecated-alias notice (router recipe, step 3).
#
#   notice.sh <old> <domain> [<verb>]
#
# Prints exactly one line:
#   /<old> is deprecated, use /<domain> <verb> instead; it will be removed in the next major release.
# With no <verb> (a tier-1 rename such as /diagnose) the line says `use /<domain> instead`.
# Exit 0; exit 2 on a usage error or a name that is not a plain skill word. Read-only, idempotent,
# sourceable. Every alias skill's step 1 runs this; tests/alias_notice.bats asserts the sentence.
set -euo pipefail

function alias-notice() {
  local old="${1:-}" domain="${2:-}" verb="${3:-}"
  local word='^[a-z0-9][a-z0-9-]*$' placeholder='^([a-z0-9][a-z0-9-]*|[<]verb[>])$'
  if [[ ! "$old" =~ $word || ! "$domain" =~ $word ]]; then
    echo "usage: notice.sh <old> <domain> [<verb>]" >&2
    return 2
  fi
  if [[ -n "$verb" && ! "$verb" =~ $placeholder ]]; then
    echo "usage: notice.sh <old> <domain> [<verb>]" >&2
    return 2
  fi
  local target="/$domain"
  [[ -n "$verb" ]] && target="/$domain $verb"
  echo "/$old is deprecated, use $target instead; it will be removed in the next major release."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  alias-notice "$@"
fi
