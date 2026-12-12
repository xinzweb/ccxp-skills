---
status: In Progress
estimation: 1
type: feature
depends_on: [T20261212-547054, T20261212-734106, T20261212-165210]
source: design T20261212-346021 (PR #334), sub-task 5
related: T20261212-346021
description: task router 5/7: migrate call sites to /task <verb>
claimed_by: cc1-9f320372:59d9197f305d4d5a
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-122198: task router 5/7: migrate call sites to /task <verb>

## Problem

- **Type**: feature
- Parent: [T20261212-346021](T20261212-346021-task-router-skill-consolidation.md), section "Proposed sub-tasks", item 5 (design merged in PR #334; read its sections 2 to 5 first).
- Scope: docs, skill bodies, scripts' strings and bats assertions, `routines.default.yml` (the `/todo list` lines there are commented out), evals; one PR per group as in design section 4.
- Goal: no unmigrated call site left, so unattended runs do not print the deprecation notice. The persona file is NOT in this task (sub-task 7).
- Sized at `/iterate` time; filed at `estimation: 1` by convention.
