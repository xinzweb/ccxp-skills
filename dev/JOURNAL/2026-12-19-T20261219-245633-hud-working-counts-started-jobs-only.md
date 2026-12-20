---
status: Done
estimation: 1
source: owner request in conversation, 2026-12-19
type: bug
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-19)

- Shipped in PR #754 (merged), https://github.com/xinzweb/ccxp-skills/pull/754; design approved in conversation (owner request, no design PR).
- One definition of running now: `hud/scripts/ledger-running.sh` (`started`, `autopilot` jq predicates, `lr-gate-count`), sourced by `ledger.sh`, `hud-lib.sh` and `dop-gate.sh`.
- `ledger.sh` `show` (new `reserved` list), `reply`, `check`, `render`, `ccxp-ledger.md`, the footer, `hud-data.sh --json` (`ledger.running`, `running_total`) and the gate no longer count `(reserved)` rows; `job next`, `start`, `finish` and `reconcile` read the raw rows and are unchanged, so numbers are never reused.
- Autopilot rows: still counted in the HUD band WORKING (they are running now, so no conflict with the owner's sentence); left out of the gate, the details WORK row and `running_total` as before.
- `/hud details` reserved line: skipped (needs a model/render change in the TypeScript HUD; `show` and the JSON expose the numbers).
- Persona text not edited: `ccxp-agent.md` is at its size cap; `reply` now lists started jobs only and `agent-pairing/hud-ledger.md` says so.
- `_session/merge-slot.sh` still refuses a slot holding only a reservation: kept on purpose (data safety, not a running count).
- Tests: `tests/running_now.bats` (7), `tests/ledger.bats` updated.
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe sums the whole touched files (`ledger.sh` is ~2000 lines); the one shellcheck error and warning are pre-existing in `hud-lib.sh` lines 36 and 736, not in changed lines.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written and seen red before the code (Phase 3.0, code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats suites run green
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr
