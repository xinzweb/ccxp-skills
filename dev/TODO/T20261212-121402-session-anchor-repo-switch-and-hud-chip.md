---
status: In Progress
estimation: 1
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: /repo switch writes active_repo only; HUD chip shows anchor and the active repo when different
claimed_by: cc1-9f320372:0ec1907b540c04f5
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-121402: Session anchor: /repo switch writes active_repo, HUD chip anchor · repo

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- `/repo switch` sets `active_repo` in the registry record; anchor, folder and bus address stay byte-identical (design sections 1, 7).
- HUD chip: `pointer · lsc-pa` when the repo differs, anchor alone otherwise; a registry file read, no process spawn. Tests in `tests/repo_active.bats` and a HUD chip test.
