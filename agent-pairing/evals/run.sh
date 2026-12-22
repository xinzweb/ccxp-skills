#!/usr/bin/env bash
# Run the ccxp-agent eval suite with `claude plugin eval`.
#
# The persona is not a plugin agent of ccxp-skills (/agent-pairing on installs it
# into the profile), and eval runs load no personal config. So this builds a
# throwaway plugin that holds the current persona, makes it the main-session agent
# (settings.json "agent") and carries the cases. See README.md next to this file.
#
# Usage: run.sh [claude plugin eval options...]
#   e.g. run.sh --case '06-*' --runs 1 --max-cost-usd 5
# Env: EVAL_OUT   results directory (default: results/<timestamp> next to this file)
#      EVAL_MODEL model for both arms (default: opus, the persona's own)
set -euo pipefail

function build_suite() {
  local here="$1" build="$2"
  mkdir -p "$build/.claude-plugin" "$build/agents" "$build/hooks"
  cp "$here/../assets/ccxp-agent.md" "$build/agents/ccxp-agent.md"
  cp -R "$here/cases" "$build/evals"
  # Jobs are stubbed: the dispatch is graded, the job itself does no work.
  cp "$here/job-stub.json" "$build/hooks/hooks.json"
  printf '{"name":"ccxp-agent-evals","version":"0.0.0"}\n' >"$build/.claude-plugin/plugin.json"
  printf '{"agent":"ccxp-agent-evals:ccxp-agent"}\n' >"$build/settings.json"
}

function main() {
  local here build out
  # Without jq the job stub cannot run, and the jobs would start for real.
  command -v jq >/dev/null || { echo "run.sh: jq is required" >&2; return 1; }
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  build="$(mktemp -d "${TMPDIR:-/tmp}/ccxp-agent-evals.XXXXXX")"
  out="${EVAL_OUT:-$here/results/$(date +%Y%m%d-%H%M%S)}"
  build_suite "$here" "$build"
  echo "suite built in $build; results go to $out" >&2
  # --trust-plugin: the plugin was just built from this checkout's own files.
  claude plugin eval "$build" --trust-plugin --model "${EVAL_MODEL:-opus}" \
    --no-publish --output-dir "$out" "$@"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
