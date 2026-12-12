---
status: Done
estimation: 1
source: /distill apply 2026-12-10 (job 1921), decision d187
description: /todo sweep orders queue.md topologically from depends_on via the /top --before mode
claimed_by:
claimed_role:
---

# T20261210-465446: /todo sweep orders queue.md from depends_on

## Problem

- **Type**: feature
- Owner decision d187: `/todo sweep` orders `queue.md` from `depends_on`; a task's open dependencies are moved ahead of it (topological order, via the `/top --before` mode), replacing the old Blocked-by-status ordering.
- Pairs with d158 and d159 (retire "Blocked by", reorder queue.md); the mechanism lives in `todo/SKILL.md` and the `_queue` scripts.
- Done: sweep reorders by `depends_on` with a bats test for a dependency queued behind its dependant; then `ledger.sh decision enforce d187 <PR>`.
- Overlaps the open queue-consumer tasks T20261125-255147 and T20261125-361713; check them first and merge scope if already covered.

## Closed (2026-12-12)

- Already on main before this run: `todo-sweep.sh` Phase 2 orders `queue.md` from `depends_on` (dependency moved immediately before its dependant, the `/top --before` behaviour; non-task `ext:`/`person:` entries ignored; a cycle exits 4 with nothing moved). Shipped by 11670b6 (T20261125-361713) and closed as the same scope in PR #250 (T20261126-213289); the derived-dependants reader is T20261125-255147.
- Test on main: `tests/todo_sweep.bats` covers ORDER_VIOLATION from a dependency queued behind its dependant, the move before the dependant, chain convergence and the cycle exit; `bats tests/todo_sweep.bats` ran 47 tests, 0 failures in this run.
- Decision d187 enforcement (`ledger.sh decision enforce d187 <PR>`) is left to the owner: it writes the owner's real ledger.
- This run only closed the task (docs PR, no code change), releasing the claim with `task_claim.sh release ... Done`.
