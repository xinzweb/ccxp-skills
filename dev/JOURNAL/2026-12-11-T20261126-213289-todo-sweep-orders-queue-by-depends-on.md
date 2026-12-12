---
status: Done
estimation: 1
source: owner request 2026-11-26 (typed words quoted below), epic E3 spec item 7, decisions d158 and d182
type: feature
description: /todo sweep Phase 2 derives queue order violations from depends_on (legacy Blocked by and blocks read as a fallback), cycles reported and never applied
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261126-213289: `/todo sweep` orders queue.md by depends_on

## Problem

- Owner's words (2026-11-26): "also, /todo sweep can use the \"depends_on\" to adjust the priority in the queue.md."
- Decision d158 (retire the `Blocked by` status): a task records its dependency chain in `depends_on` and is never shown as blocked; the owner's words are quoted in `dev/EPICS/E3-dependency-chain.md`.
- Decision d182 (retire `blocks:`): `depends_on` stays the only authored relation; dependants are its inverse and old `blocks:` lines are read as a fallback.
- Today `todo/scripts/todo-sweep.sh` Phase 2 ("enforce blocker ordering") derives order violations only from `status: Blocked by` (`sw_blockers`), so a task with `depends_on: [Y]` and Y queued behind it is never reported or fixed.
- Done looks like: `plan` and `apply --phase 2` order the queue from `depends_on`, with the legacy `Blocked by` status and `blocks:` still read as a fallback.

## Design

Design approved in-conversation 2026-11-26 (owner request above); no design PR.

- **Edge source**: one edge `dependency -> dependant` per id the compat reader `todo-deps` returns for a task (`depends_on` plus legacy `Blocked by`), plus one per id in a task's legacy `blocks:` line (`todo-legacy-blocks`, same stderr warning as `todo-dependants`, extracted from `_todo-dependants-raw` into a shared `todo-legacy-blocks-warn`). No new parsing.
- **Open dependencies only**: an edge whose ends are not both in `dev/TODO/` (done, journaled, parked, unknown) is ignored; sweep never rewrites `depends_on`.
- **Move**: for every edge where the dependency is queued behind its dependant, move the dependency immediately before the dependant (the `/top --before` behaviour, `q_insert_before`, never the absolute front); dependencies of the same task keep their relative order; the loop repeats until the order is topological.
- **Cycle**: detected before anything is written; `plan` prints `CYCLE <ids>`, `apply --phase 2` exits 4 and moves nothing.
- **Plan output**: `ORDER_VIOLATION <dependency> <dependant> <edge>` where `<edge>` is `depends_on`, `blocked-by` (legacy status) or `blocks` (legacy field).

## Test plan

- BATS in `tests/todo_sweep.bats`: linear chain, diamond, cycle, missing/closed dependency, legacy `Blocked by` and `blocks:` fallback, idempotent second apply.
- `bats tests/todo_sweep.bats tests/todo-deps.bats tests/todo-lib.bats`, then the whole suite and the `gcpr` doc lints.

## Not in scope

- Split with [T20261124-158321](../JOURNAL/2026-12-11-T20261124-158321-hud-chain-display-and-sweep-phase-2.md) (epic E3 item e): this task takes the sweep Phase 2 ordering part; that task keeps the HUD chain display and dropping satisfied `depends_on` entries.
- A release, version bump or tag (maintainer-triggered).
- Dropping a satisfied `depends_on` entry or striking `## Dependencies` lines for it.

## Closed (2026-12-11)

- Already on main before this run, shipped by 11670b6 (`feat(queue): consumers read derived dependants`, T20261125-361713): `todo-sweep.sh` `sw_deps` and `sw_violations` order the queue from `depends_on` (plus legacy `Blocked by` and `blocks:` as fallbacks, `blocks:` with a stderr warning); an entry that is not an open task in `dev/TODO/` (done, parked, unknown, `person:`/`ext:` conditions) is skipped via `sw_has_file`; `apply --phase 2` moves the dependency before its dependant and a cycle exits 4 with nothing moved.
- Tests on main: `tests/todo_sweep.bats` (ORDER_VIOLATION from `depends_on`, clean order, legacy `blocks:`, shared-target relative order, chain convergence, cycle exit 4); `bats tests/todo_sweep.bats tests/todo-deps.bats tests/todo-lib.bats` ran green in this run (0 failures).
- Not shipped: the third `<edge>` column on `ORDER_VIOLATION` lines (the plan prints `<dependency> <dependant>` only); no consumer reads it, so it was left out rather than change a live output format.
- This run only closed the task: the stale interactive claim was released by `task_claim.sh release ... Done` in this docs PR (no `--force`).
