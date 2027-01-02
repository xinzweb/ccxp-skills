#!/usr/bin/env bash
# job-gates.sh: print the standard merge-gate and authorization paragraph (d101) so job prompts,
# the autopilot dispatch prompt and CI-failure prompts paste one text instead of re-typing it.
#   job-gates.sh [print] [--repo <owner/repo>] [--task <T-id>] [--authz "<a script's own fixed sentence>" | --authz-file <file|->]
# The owner's words go in with --authz-file: typed inside quotes, a shell runs the backticks and $(..) they hold.
# Output is one paragraph on stdout. Edit the wording here only.
set -euo pipefail

function job-gates() {
  local repo="" task="" authz=""
  [ "${1:-}" = print ] && shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo) repo="${2:?--repo needs a value}"; shift 2 ;;
      --task) task="${2:?--task needs a value}"; shift 2 ;;
      --authz) authz="${2:?--authz needs a value}"; shift 2 ;;
      --authz-file) authz="$(cat -- "${2:?--authz-file needs a file or -}")" || return 2; shift 2
        [ -n "$authz" ] || { echo "job-gates: --authz-file is empty" >&2; return 2; } ;;
      *) echo "usage: job-gates.sh [print] [--repo <owner/repo>] [--task <T-id>] [--authz \"<text>\" | --authz-file <file|->]" >&2; return 2 ;;
    esac
  done
  local scope="" auth
  [ -n "$repo" ] && scope=" in ${repo}"
  [ -n "$task" ] && scope="${scope} for ${task}"
  if [ -n "$authz" ]; then
    auth="Authorization${scope}: ${authz}"
  else
    auth="Merge, push or release only where the user authorized it${scope} (quote that authorization); with none quoted, ask or stop with NEEDS INPUT"
  fi
  printf '%s\n' "Merge gates (d101): commit-producing work goes through /drive (its claim, implementation and separate task-close PRs, as /drive defines them). Every PR needs green CI with ALL required checks finished (never merge while any check is pending) and a fresh independent review posted on the PR (none for a claim or release PR that \`review-state.sh --verdict\` calls proven). Merge only through /pr address with \`gh pr merge --rebase\`; never \`--admin\` or any branch-protection bypass, never \`--auto\` by hand. ${auth}."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  job-gates "$@"
fi
