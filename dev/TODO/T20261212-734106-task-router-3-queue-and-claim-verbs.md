---
status: In Progress
estimation: 1
type: feature
depends_on: [T20261212-134335]
source: design T20261212-346021 (PR #334), sub-task 3
related: T20261212-346021
description: task router 3/7: top, bottom, stage, claim, release verbs
claimed_by: cc1-9f320372:7771bd30523ea48a
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-734106: task router 3/7: top, bottom, stage, claim, release verbs

## Problem

- **Type**: feature
- Parent: [T20261212-346021](T20261212-346021-task-router-skill-consolidation.md), section "Proposed sub-tasks", item 3 (design merged in PR #334; read its sections 2 to 5 first).
- Scope: verbs `top`, `bottom`, `stage`, `claim`, `release`; alias the four old skills (`/claim release` forwards to `release`).
- Uses `_task/deprecated.sh` from sub-task 1; may run in parallel with sub-task 2.
- Sized at `/iterate` time; filed at `estimation: 1` by convention.
