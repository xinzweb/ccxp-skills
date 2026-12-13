---
status: Done
estimation: 2
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: migrate-isolation classifier sorts by anchor and hub membership with owner-answer defaults; includes the xinzweb/ccxp-skills fix
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-344514: Session anchor: /migrate rework by anchor and hub membership

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- Rework the classifier (`_session/migrate-isolation.sh`) to sort by anchor and hub `## Members` (exact anchor name beats membership); defaults: ccxp-skills rows to `ccxp-skills`, personal and Mac rows to `pointer`, n185 reachy to `reachy-mini`, Synx-Data-Labs rows and k3 `skip` (design section 8, d98).
- The bug T20261212-481207 (rows starting `xinzweb/ccxp-skills` unplaced) is already fixed standalone (bats case in `tests/session_migrate_isolation.bats`); keep that case passing. Tests never touch the real profile; /migrate apply is not run.

## Closed (2026-12-12)

- Shipped in the PR that carries this journal move (`_session/migrate-isolation.sh`, `tests/session_migrate_isolation.bats`).
- Met: rows sort by anchor and hub membership (known anchor named like the repo, else the hub whose `## Members` lists it, else the current anchor `CCXP_SESSION`, else the repo name); owner-answer defaults (d98) are pre-filled in the review file (`slot:`), still confirmed by the owner (apply refuses without a reviewed file); HUB.md read through `todo-hub.sh`'s parser, read only, missing or unreadable means no members. Test: `tests/session_migrate_isolation.bats` anchor cases plus the unchanged T20261212-481207 case.
- Unverified: a run against the live profile (owner step; /migrate apply was not run).

## Skills invoked

- TDD: yes, code-class (tests added with the change)
- Verification: yes, pre-pr, doc-impact clean
- Diagnosing bugs: no, did not get stuck
- Receiving code review: see PR review comment
