---
status: In Progress
estimation: 2
depends_on: [T20261215-142642]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot-state.sh gains the scanner: visit_log and lap state, next-visit (tiers, cursor, foreign skip, no --skip-gated), visit, lap-end; old state files still read
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-118117: Scanner state: visit_log, lap, next-visit, visit, lap-end

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: autopilot-state.sh gains the scanner: visit_log and lap state, next-visit (tiers, cursor, foreign skip, no --skip-gated), visit, lap-end; old state files still read

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: an old state file with `holds` and `cursors` must still read, and nothing is renamed or removed that a caller types.

## Solution

- State keys `visit_log` (`{id: {at, verdict advanced|stalled|not-ready, reason, snapshot}}`) and `lap` (`{n, started_at, visited, progress}`), additive; `_ap_fresh` carries `visit_log` across `off` and `start`; pruned of ids that left `dev/TODO`.
- `next-visit [root] [--urgent]`, `visit <id> <verdict> "<reason>" <snapshot>`, `lap-end` as in the parent design section "The scanner". `next-visit` lists with `todo-next.sh --ids` without `--skip-gated`, skips a foreign `target-repo` by rule, replaces a task with open dependencies by its first free leaf, keeps hub pins first.
- Compat: the hold commands, `top`, `pickable` and `cursors` keep working untouched; an old file with `holds`, `cursors` and the retired `visits` still reads, and `visit_log` survives every `_ap_update`.
- Header usage text in `autopilot-state.sh` documents the new commands.

## Test plan

- [ ] `tests/autopilot_state.bats` (fixture state and repo via `mktemp -d`, `AUTOPILOT_STATE_FILE` set): cursor wrap and lap detection, a busy slot keeps the lap open, `lap-end` idle/continue with `lap.progress` seeded directly in the fixture (the `record progress` path is S3b), foreign repo skipped, gated task still visited, old-state compat, `visit_log` survives writes and an `off`/`start`.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] The scanner walk works: `tests/autopilot_state.bats` (`next-visit`, `visit`, `lap-end`).
- [ ] Foreign repo skipped by rule: `tests/autopilot_state.bats`.
- [ ] Old state files still read: `tests/autopilot_state.bats` (holds, cursors, visits fixtures).
- [ ] `claude plugin validate .` shows zero warnings.
