#!/usr/bin/env bash
# interventions.sh --since ISO [--ledger FILE]
#
# Two /retro measures from PR and ledger data (no new concept):
#   1. deviation rate: share of PRs touched in the window where a human stepped
#      in. A PR counts when it has any of: a CHANGES_REQUESTED review by a
#      non-bot account, a commit with no "Co-Authored-By: Claude" trailer (a
#      human pushed), or was closed unmerged (rejected).
#   2. review list: each such PR with its reasons, traced to the task id (from
#      the branch name or title) and, when the ledger still holds that task's
#      job row, the saved prompt and context path.
# Merge commits are ignored. So are claim-tool commits (a `Ccxp-Tool:` trailer, or the
# legacy "chore(todo): [release ]claim T<id>" headline from before the trailer) when every
# file in the PR is under dev/TODO or dev/PARKING: the tool commits without a Claude
# trailer, so they are not a human step. (gh lists at most 100 files per PR; a claim PR has 1-2.) Any other commit, or any other file, still counts. The denominator is every PR created in the window
# (human-authored ones count as interventions). The trace only sees running
# ledger rows, so a finished job has an empty prompt/context.
# Ledger side (counts only): Next items a human closed in the window, and
# restarts (`resumed`) of running jobs.
#
# Note: --limit 40 (GraphQL node cap with commits+reviews); a full list means a floor.
# Env: INTERVENTIONS_GH gh command (default `gh`)
#      CCXP_LEDGER_FILE ledger (else <profile dir>/ccxp-ledger.json)
# Prints JSON. Read-only. Exit 2 usage, 3 gh failure (nothing printed).
set -euo pipefail

function interventions-main() {
  local since="" ledger="" root
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --since) since="${2:?--since needs an ISO time}"; shift 2 ;;
      --ledger) ledger="${2:?--ledger needs a file}"; shift 2 ;;
      -h|--help) sed -n '2,/^set -/p' "$0" | sed 's/^# \{0,1\}//; /^set -/d'; return 0 ;;
      *) echo "interventions.sh: unknown option '$1'" >&2; return 2 ;;
    esac
  done
  [ -n "$since" ] || { echo "usage: interventions.sh --since ISO [--ledger FILE]" >&2; return 2; }
  if [ -z "$ledger" ]; then
    # shellcheck source=/dev/null
    [ -r "$root/_session/profile-dir.sh" ] && . "$root/_session/profile-dir.sh"
    ledger="${CCXP_LEDGER_FILE:-${CCXP_PROFILE_DIR:-}/ccxp-ledger.json}"
  fi
  local -a gh_cmd
  if [ -n "${INTERVENTIONS_GH:-}" ]; then read -r -a gh_cmd <<<"$INTERVENTIONS_GH"; else gh_cmd=(gh); fi

  local prs
  prs="$("${gh_cmd[@]}" pr list --state all --search "created:>=${since%%T*}" \
    --json number,title,state,mergedAt,createdAt,headRefName,reviews,commits,files --limit 40)" || {
    echo "interventions.sh: gh pr list failed; nothing printed" >&2; return 3; }
  local led='{}'
  [ -r "$ledger" ] && led="$(jq -c . "$ledger" 2>/dev/null || echo '{}')"

  jq -n --argjson prs "$prs" --argjson led "$led" --arg since "$since" '
    def isbot: (. // "") | test("bot|^github-actions$"; "i");
    def task: ((.headRefName + " " + .title) | ascii_upcase
               | capture("(?<t>T[0-9]{8}-[0-9]{6})") | .t) // "";
    def toolc: ((.messageBody // "") | test("(^|\n)Ccxp-Tool: "))
               or ((.messageHeadline // "") | test("^chore\\(todo\\): (release )?claim T[0-9]{8}-[0-9]{6}"));
    ($led.running // []) as $run
    | [ $prs[] | select(.createdAt >= $since)
        | . as $p
        | ([ (.reviews // [])[] | select(.state == "CHANGES_REQUESTED" and (.author.login | isbot | not)) ] | length) as $cr
        | (((.files // []) | length) > 0 and all((.files // [])[]; .path | test("^dev/(TODO|PARKING)/"))) as $taskonly
        | ([ (.commits // [])[] | select((((.messageBody // "") | test("Co-Authored-By: Claude"; "i")) or ((.messageHeadline // "") | test("^Merge ")) or ($taskonly and toolc)) | not) ] | length) as $hc
        | (.state == "CLOSED" and .mergedAt == null) as $rej
        | { pr: .number, title: .title, task: task,
            reasons: ([ (if $cr > 0 then "changes_requested" else empty end),
                        (if $hc > 0 then "human_commit" else empty end),
                        (if $rej then "closed_unmerged" else empty end) ]) } ] as $all
    | [ $all[] | select(.reasons | length > 0)
        | . as $x
        | . + (([ $run[] | select(.task == $x.task and $x.task != "") ] | first) as $j
               | { prompt: ($j.prompt // ""), context: ($j.context // "") }) ] as $dev
    | { since: $since,
        prs: { total: ($all | length), truncated: (($prs | length) >= 40), intervened: ($dev | length),
               deviation_rate_pct: (if ($all | length) == 0 then 0
                                    else ((($dev | length) * 1000 / ($all | length) | round) / 10) end) },
        ledger: { human_next_closed: ([ ($led.done // [])[] | select(.closed_at >= $since) ] | length),
                  job_restarts: ([ $run[] | (.resumed // 0) ] | add // 0) },
        review: $dev }'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  interventions-main "$@"
fi
