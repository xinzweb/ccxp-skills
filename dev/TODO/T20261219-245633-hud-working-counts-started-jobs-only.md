---
status: In Progress
estimation: 1
source: owner request in conversation, 2026-12-19
type: bug
claimed_by: cc1-9f320372:280f7686e806b71e
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261219-245633: HUD WORKING counts only started jobs, not "(reserved)" number reservations

## Problem

- **Type**: bug
- Owner: "WORKING is jobs running NOW, not just the ID reserved."
- `ledger.sh job next` reserves a job number as a running row titled "(reserved)" (flags empty, no start time).
- A dispatcher ledger held 4 such rows (1164, 1192, 1320, 1342) and no real job; the HUD showed `WORKING (4)`.
- `agent-pairing/scripts/dop-gate.sh` already skips "(reserved)" rows and autopilot rows, so the gate and the HUD disagree on "running now".
- Fix every place that counts or lists running rows, using ONE shared helper (in `ledger.sh` or `hud-lib.sh`) that the gate and the HUD both call:
  - HUD jobs cell (`WORKING (N)` and `READY`)
  - `/hud details` (WORK row, "profile total: M running", per-session counts)
  - `hud-data.sh --json` (`ledger.running`, `running_total`)
  - `ledger.sh` subcommands `reply`, `show`, `stats`, `check`
  - persona text in `agent-pairing/` and `agents/` about what to list under Running
  - `dop-gate.sh`
- Definition: a running row is a real started job, not a "(reserved)" reservation; keep dop-gate's autopilot exclusion and today's HUD autopilot display unless it contradicts the owner's sentence (then report, do not guess).
- Reserved-only numbers must never be reused; `reconcile`, `start` (reservation to running) and `finish` behave as before.
- Optional: dim `reserved: 1164, 1192` line in `/hud details`, not counted anywhere, only if small and HUD conventions allow.
- Tests first: reserved-only ledger shows WORKING 0 / READY; reserved plus one real job shows 1; gate and HUD agree on the same fixture. Update README/HELP where the count is described.
- PATCH-level fix: no version bump, tag or release beyond what a PR requires.
