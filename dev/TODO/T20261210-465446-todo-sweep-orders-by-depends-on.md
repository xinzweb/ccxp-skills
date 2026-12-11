---
status: Open
estimation: 1
source: /distill apply 2026-12-10 (job 1921), decision d187
description: /todo sweep orders queue.md topologically from depends_on via the /top --before mode
---

# T20261210-465446: /todo sweep orders queue.md from depends_on

## Problem

- **Type**: feature
- Owner decision d187: `/todo sweep` orders `queue.md` from `depends_on`; a task's open dependencies are moved ahead of it (topological order, via the `/top --before` mode), replacing the old Blocked-by-status ordering.
- Pairs with d158 and d159 (retire "Blocked by", reorder queue.md); the mechanism lives in `todo/SKILL.md` and the `_queue` scripts.
- Done: sweep reorders by `depends_on` with a bats test for a dependency queued behind its dependant; then `ledger.sh decision enforce d187 <PR>`.
- Overlaps the open queue-consumer tasks T20261125-255147 and T20261125-361713; check them first and merge scope if already covered.
