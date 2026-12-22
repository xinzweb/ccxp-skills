#!/usr/bin/env bash
# ledger-running.sh: the ONE definition of "running now" (T20261219-245633). Sourced by ledger.sh, hud-lib.sh and
# agent-pairing/scripts/dop-gate.sh; defines variables and functions only, runs nothing.
#   running now = a started job: a row of `.running` that is not a "(reserved)" number reservation.
# `ledger.sh job next` takes a job number by adding a "(reserved)" running row (no flags, no start time) that `start` fills in.
# The row keeps the number from being reused (reconcile, start and finish read the raw rows), but nothing runs: it is never
# counted or listed as running (HUD WORKING, /hud details, ledger.sh show/reply/render/check, the dispatcher's throttle gate).
# `autopilot` is a second, separate question: autopilot rows ARE running now and the HUD band shows them; the gate and the
# details WORK / profile total leave them out because the autopilot has its own max_dop.
#   jq: reserved, autopilot, started    (row predicates; a row must be an object)
#   bash: lr-gate-count <ledger.json> [skip-job]   rows the throttle gate counts: started, not autopilot, not row <skip-job>
# A QUEUED job (T20261220-268959: one the gate refused, held with its prompt by `ledger.sh queue add`) is a row of the separate `.queued` array,
# never of `.running`: it is not running now, so none of the above ever sees it. The HUD counts it apart (`queued` in hud-data, `⏳ n` on the screen).
LEDGER_JQ_RUNNING='def reserved: ((.title | strings // "") == "(reserved)");
  def autopilot: (((.flags | strings // "") | split(",") | index("autopilot")) != null);
  def started: (reserved | not);
'

lr-gate-count() {
  local f="${1:-}" skip="${2:-}"
  [ -r "$f" ] || { echo 0; return 0; }
  jq -r --arg skip "$skip" "$LEDGER_JQ_RUNNING"'[(.running // [])[] | select(type == "object") | select(started and (autopilot | not))
    | select(($skip == "") or ((.job | tostring) != $skip))] | length' "$f" 2>/dev/null
}
