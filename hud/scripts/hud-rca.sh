#!/usr/bin/env bash
# RCA progress for the ccxp-hud band (T20261211-217400, part of T20261123-424791).
#
#   hud-rca-json <grace-minutes>
#
# Prints ONE line: `null` when there is nothing to show, else
#   {"done","total","unhandled","items":[{"ts","run","workflow","state","age"}]}
# built from `alerts-due.sh list` (the local alert-state file the persona writes with `alerts-due.sh record`;
# last 7 days; a `-` run id or workflow means empty). Local file only: no Slack, no network.
#   total      = alerts in the last 7 days (lines with an unknown state are dropped)
#   done       = alerts in state `done`
#   unhandled  = alerts in state `reported` or `unhandled` whose age is above the grace (`running` never counts)
#   items      = newest first, at most 20; age = whole minutes since the alert's ts (never negative)
# The grace is rounded and clamped into 0..1440; a non-number means 30. `null` also when the helper fails.
# Test hooks: CCXP_ALERTS_NOW (epoch seconds, same as alerts-due.sh), CCXP_ALERTS_DIR.

_HR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

hud-rca-json() {
  local grace="${1:-30}" alerts rows now
  [[ "$grace" =~ ^[0-9]+([.][0-9]+)?$ ]] || grace=30
  alerts="$_HR_DIR/../../agent-pairing/scripts/alerts-due.sh"
  [ -r "$alerts" ] || { echo null; return 0; }
  rows=$(bash "$alerts" list 2>/dev/null) || rows=""
  [ -n "$rows" ] || { echo null; return 0; }
  now="${CCXP_ALERTS_NOW:-$(date +%s)}"
  [[ "$now" =~ ^[0-9]+$ ]] || now=$(date +%s)
  printf '%s\n' "$rows" | jq -R -s -c --argjson now "$now" --argjson grace "$grace" '
    ([$grace | round | if . < 0 then 0 elif . > 1440 then 1440 else . end][0]) as $g
    | split("\n") | map(select(length > 0) | split("\t"))
    | map(select(length >= 2 and (.[1] | IN("reported", "running", "done", "unhandled")) and (.[0] | test("^[0-9]+[.][0-9]+$"))))
    | map({ts: .[0], state: .[1],
           run: (if (.[2] // "-") == "-" then "" else .[2] end),
           workflow: (if (.[3] // "-") == "-" then "" else .[3] end),
           age: ((($now - (.[0] | split(".")[0] | tonumber)) / 60) | floor | if . < 0 then 0 else . end)})
    | if length == 0 then null else
        {done: (map(select(.state == "done")) | length),
         total: length,
         unhandled: (map(select((.state == "reported" or .state == "unhandled") and .age > $g)) | length),
         items: (sort_by(.ts | tonumber) | reverse | .[:20])}
      end' 2>/dev/null || echo null
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  hud-rca-json "$@"
fi
