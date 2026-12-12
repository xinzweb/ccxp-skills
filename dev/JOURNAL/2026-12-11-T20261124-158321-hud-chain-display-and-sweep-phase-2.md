---
status: Done
estimation: 2
source: owner request 2026-11-24 (decision d158), epic E3
description: HUD shows the dependency chain and a waiting-on-deps count instead of held; sweep Phase 2 drops satisfied depends_on entries (the depends_on ordering moved to T20261126-213289)
claimed_by:
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261124-158321: HUD chain display and sweep Phase 2

## Problem

- **Type**: feature
- Epic E3 (`dev/EPICS/E3-dependency-chain.md`); owner's words: "I want to remove 'blocked', and replace by its dependency chain."
- Do: HUD (`hud/scripts/hud-lib.sh`, `hud/README.md`, `hud/HELP.md`) replaces held with the chain of the driven task (`T1 -> T2 -> T3`, depth) and a `waiting on deps` count; human-only conditions get their own count from `needs:`. `todo-sweep.sh` Phase 2 (owner rule d159: when a chain is detected, `queue.md` is reordered to follow it, blockers ahead of dependants, via `/todo sweep`): the reordering from the dependency graph moved to T20261126-213289; here: drop satisfied `depends_on` entries, never rewrite status.
- Rebase on the HUD jobs in flight before starting; tests: `tests/hud_queue_source.bats`, `tests/hud_lib.bats`, `tests/todo_sweep.bats`. Then file the deprecation task that removes `Blocked by` and the compat reader, and record the epic open question Q5 (window length) in this task's Closed section.
- Split (2026-11-26): the sweep Phase 2 ordering from `depends_on` (plan/apply, cycle, tests) moved to [T20261126-213289](../TODO/T20261126-213289-todo-sweep-orders-queue-by-depends-on.md); this task keeps the HUD part and dropping satisfied `depends_on` entries.

## Closed (2026-12-11)

- Already on main before this run: the `held` bucket was gone (T20261125-187172 made the queue bucket count open `depends_on`); the `depends_on` ordering moved to T20261126-213289.
- Shipped here: the queue cell is labelled `waiting on deps` (band `6w`; JSON key `blocked` unchanged for older readers) and a new `needs` count (`1 needs a human`, band `1h`) counts tasks with a non-empty `needs:`; the helper JSON gains `chain` (claimed task to first open leaf, from `todo-deps.sh chain --json`) and details show `chain T1 -> T2 -> T3 (depth 2)` on the CLONE row.
- `/todo sweep` Phase 2: new `DEPDROP` plan line and `DEPENDENCY-DROPPED` apply step remove a `depends_on` entry whose task left `dev/TODO/` (a parked dependency is kept), drop the key when none is left, strike the `## Dependencies` line, and never rewrite status.
- Tests: `bats tests/hud_lib.bats tests/hud_queue_source.bats tests/hud_data.bats tests/todo_sweep.bats tests/hud_help.bats` green (181); `claude plugin test .` 2 known failures only (T20261211-332871).
- Epic E3 Q5 (deprecation window length for `Blocked by`): one minor release after this ships, then removal; filed as T20261211-125733.
- Follow-up filed: T20261211-125733 (remove `Blocked by` status and the compat reader).
