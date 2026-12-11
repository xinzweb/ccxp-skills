#!/usr/bin/env bash
# delivery_marker.sh — decide the `--marker yes|no` fact for run_plan.sh
# (T20261211-272094; design: dev/docs/customer-support-run-design.md).
# run_plan.sh trusts --marker, so the *caller* must prove the
# `<!-- cs-delivered -->` comment was written by the account running
# `/customer-support run` (the one that posted it through transition.sh deliver),
# never by a customer who pasted the marker into their own comment. Read-only.
#
# Usage:
#   delivery_marker.sh check <login>            issue JSON (`gh issue view --json comments`) on stdin;
#                                               prints `yes` only if a comment authored by <login>
#                                               has a line equal to the marker, else `no`
#   delivery_marker.sh check-issue <owner/repo> <issue>
#                                               fetch the comments and the authenticated login, then check
# Fails closed: an unknown own login or unreadable comments exit 1 and print nothing,
# so the planner never sees a `yes` it could not prove.
# Exit: 0 printed yes/no, 1 cannot determine, 2 usage.
set -euo pipefail

_CS_DM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CS_DM_MARKER="<!-- cs-delivered -->"

# cs-dm-check <login> — stdin JSON -> yes|no.
cs-dm-check() {
  local login="${1:?login required}" json
  json=$(cat)
  jq -e . >/dev/null 2>&1 <<<"$json" || { echo "error: comments JSON unreadable" >&2; return 1; }
  jq -r --arg login "$login" --arg marker "$CS_DM_MARKER" '
    [(.comments // [])[]
      | select((.author.login // "" | ascii_downcase) == ($login | ascii_downcase))
      | select((.body // "") | split("\n") | map(sub("\r$"; "")) | index($marker) != null)]
    | if length > 0 then "yes" else "no" end' <<<"$json"
}

# cs-dm-check-issue <owner/repo> <issue> — uses the labels.sh gh seam (CS_GH).
cs-dm-check-issue() {
  local repo="${1:?owner/repo required}" issue="${2:?issue required}" me json
  # shellcheck source=./labels.sh
  source "${_CS_DM_DIR}/labels.sh"
  me=$(cs-gh api user --jq .login 2>/dev/null) || me=""
  [[ -n "$me" ]] || { echo "error: cannot determine the authenticated login" >&2; return 1; }
  json=$(cs-gh issue view "$issue" --repo "$repo" --json comments 2>/dev/null) \
    || { echo "error: cannot read issue comments" >&2; return 1; }
  cs-dm-check "$me" <<<"$json"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  case "${1:-}" in
    check) shift; cs-dm-check "$@" ;;
    check-issue) shift; cs-dm-check-issue "$@" ;;
    *) echo "usage: delivery_marker.sh check <login> < issue.json | check-issue <owner/repo> <issue>" >&2; exit 2 ;;
  esac
fi
