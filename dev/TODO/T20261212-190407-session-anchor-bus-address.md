---
status: In Progress
estimation: 1
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: bus address is profile/anchor built from the registry; anchors that slugify alike are refused
claimed_by: cc1-9f320372:7e5656ca240b35f1
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-190407: Session anchor: bus address from the anchor, slug-clash refusal

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- Bus address `<profile>/<anchor>` from the registry; unknown anchor rejected with nothing written; two anchors with the same bus slug refused (design section 6). T20261211-135660 stays as the base. Test: `tests/bus.bats` address case.
