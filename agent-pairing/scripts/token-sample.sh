#!/usr/bin/env bash
# token-sample.sh: per-transcript token totals of the most recent Claude Code transcripts, a first cost sample for
# the delivery verifier (T20261218-660507; the design left the cost UNKNOWN). Read-only; prints numbers only, no transcript text.
#
#   token-sample.sh [--dir <projects-dir>] [--limit N]
# Default dir: <profile dir>/projects (_session/profile-dir.sh). One line per transcript, newest first:
#   <msgs> msgs  in <input>  out <output>  cache-read <n>  cache-create <n>  <file basename>
# Messages are counted once per message id. Needs jq.
set -euo pipefail

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"

function token-sample() {
  local dir="${CCXP_PROFILE_DIR:-}/projects" limit=10 f
  while [ $# -gt 0 ]; do
    case "$1" in
      --dir) [ $# -ge 2 ] || { echo "usage: token-sample.sh [--dir D] [--limit N]" >&2; return 64; }; dir="$2"; shift 2 ;;
      --limit) [ $# -ge 2 ] && [[ "$2" =~ ^[0-9]+$ ]] || { echo "usage: token-sample.sh [--dir D] [--limit N]" >&2; return 64; }; limit="$2"; shift 2 ;;
      *) echo "usage: token-sample.sh [--dir D] [--limit N]" >&2; return 64 ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || { echo "token-sample: needs jq" >&2; return 1; }
  [ -n "${CCXP_PROFILE_DIR:-}" ] || [ "$dir" != "/projects" ] || { echo "token-sample: no profile dir, pass --dir" >&2; return 1; }
  [ -d "$dir" ] || { echo "token-sample: no such dir" >&2; return 1; }
  while IFS= read -r f; do
    jq -rs --arg n "$(basename "$f")" '
      [.[] | select(.message.usage? and .message.id?) | {id: .message.id, u: .message.usage}] | unique_by(.id) as $m
      | "\($m | length) msgs  in \([$m[].u.input_tokens // 0] | add // 0)  out \([$m[].u.output_tokens // 0] | add // 0)  cache-read \([$m[].u.cache_read_input_tokens // 0] | add // 0)  cache-create \([$m[].u.cache_creation_input_tokens // 0] | add // 0)  \($n)"' "$f" 2>/dev/null || true
  done < <(find "$dir" -name '*.jsonl' -type f -exec ls -t {} + 2>/dev/null | head -n "$limit")
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  token-sample "$@"
fi
