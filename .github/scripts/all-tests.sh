#!/usr/bin/env bash
# .github/scripts/all-tests.sh — the one result of the test pipeline (T20261226-408699).
#
# Env: NEEDS  '${{ toJSON(needs) }}' of the all-tests job
#      EVENT  the GitHub event name
# Exit 0 only when every job in NEEDS succeeded, or was skipped by one of two rules:
#   the changes job succeeded and said run=false (only task notes and plain docs changed), or
#   repeat-changed-tests on a push to main (the PR repeated them before the merge).
# A failed, cancelled, otherwise skipped or missing job is red.
set -euo pipefail

function all-tests() {
  local report
  if ! report="$(jq -r --arg event "${EVENT:-}" '
      if (type != "object") or (has("changes") | not) then "RED the changes job: missing"
      else
        ((.changes.result == "success") and (.changes.outputs.run == "false")) as $docs_only
        | to_entries[]
        | .key as $job
        | (.value.result // "missing") as $result
        | (if $result == "success" then "ok "
           elif $result == "skipped" and $job != "changes"
                and ($docs_only or ($job == "repeat-changed-tests" and $event == "push")) then "ok "
           else "RED" end) + " \($job): \($result)"
      end' <<<"${NEEDS:-}")" || [[ -z "$report" ]]; then
    echo "all-tests: no job results to read" >&2
    return 1
  fi
  printf '%s\n' "$report"
  ! grep -q '^RED' <<<"$report"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  all-tests
fi
