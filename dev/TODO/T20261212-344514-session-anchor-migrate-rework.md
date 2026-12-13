---
status: In Progress
estimation: 2
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: migrate-isolation classifier sorts by anchor and hub membership with owner-answer defaults; includes the xinzweb/ccxp-skills fix
claimed_by: cc1-9f320372:00619a4af3dd05cf
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-344514: Session anchor: /migrate rework by anchor and hub membership

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- Rework the classifier (`_session/migrate-isolation.sh`) to sort by anchor and hub `## Members` (exact anchor name beats membership); defaults: ccxp-skills rows to `ccxp-skills`, personal and Mac rows to `pointer`, n185 reachy to `reachy-mini`, Synx-Data-Labs rows and k3 `skip` (design section 8, d98).
- The bug T20261212-481207 (rows starting `xinzweb/ccxp-skills` unplaced) is already fixed standalone (bats case in `tests/session_migrate_isolation.bats`); keep that case passing. Tests never touch the real profile; /migrate apply is not run.
