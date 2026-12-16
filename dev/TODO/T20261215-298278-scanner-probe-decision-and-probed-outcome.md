---
status: Design
estimation: 2
depends_on: [T20261215-118117]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot-state.sh gains probe-decision with the probe_recheck_hours bound, the probed outcome from the [probe] mark, and the cap exemption
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-298278: Scanner: probe-decision, 24 h recheck, probed outcome, cap exemption

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: autopilot-state.sh gains probe-decision with the probe_recheck_hours bound, the probed outcome from the [probe] mark, and the cap exemption

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: an old state file with `holds` and `cursors` must still read, and nothing is renamed or removed that a caller types.

## Solution

- `probe-decision <id> <verdict> <snapshot>`: `NOT-READY` skips; `READY` dispatches unless the last visit `stalled` with the same snapshot and is younger than `probe_recheck_hours` (config key, default 24, validated like the other keys).
- `classify` returns `probed` for a report with a `[probe]` NEEDS-ATTENTION line and no MERGED or ADVANCED line; `record probed` changes no cycle counter, is not progress, wakes in 60 s; `record progress` sets `lap.progress`; a `[probe]` stop that merged is `progress`.
- The cap: `cap` counts `cycles_today`, so probed stops never consume `daily_cycle_cap`.

## Test plan

- [ ] `tests/autopilot_state.bats`: the decision table (NOT-READY, READY first time, READY unchanged under and over 24 h, READY changed), `classify` of the `[probe]` shapes, `record probed` and the cap, a no-progress lap goes idle through `lap-end`.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] `probe-decision` and the 24 h bound: `tests/autopilot_state.bats`.
- [ ] Probes do not consume `daily_cycle_cap`: `tests/autopilot_state.bats` (`record probed`, `cap`).
- [ ] A no-progress lap idles for `idle_retry_minutes`: `tests/autopilot_state.bats` (`lap-end`, `delay idle`).
- [ ] `claude plugin validate .` shows zero warnings.
