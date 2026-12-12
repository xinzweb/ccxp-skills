---
status: Open
estimation: 1
type: feature
source: design T20261212-346021 (PR #334), sub-task 1
related: T20261212-346021
description: task router 1/7: router core, deprecation helper, new/migrate/track verbs
---

# T20261212-134335: task router 1/7: router core, deprecation helper, new/migrate/track verbs

## Problem

- **Type**: feature
- Parent: [T20261212-346021](T20261212-346021-task-router-skill-consolidation.md), section "Proposed sub-tasks", item 1 (design merged in PR #334; read its sections 2 to 5 first).
- Scope: `task/SKILL.md`, `_task/deprecated.sh` (+ README entry), verbs `new`, `migrate`, `track`; alias the three old skills (`/new-task`, `/migrate-task`, `/to-task`) printing the fixed deprecation notice.
- Add bats for the helper and for forwarding; retarget `migrate/SKILL.md` mentions of `/migrate-task` (2 places on main, per PR #334 review).
- Owner's wording for the notice: "deprecated, using /task <verb> instead, will be removed in next major release".
- Sized at `/iterate` time; filed at `estimation: 1` by convention.
