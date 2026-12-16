---
status: In Progress
scheduled: 2026-12-14
estimation: 1
depends_on: [T20261215-215382]
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: chore
description: the weekly review lists rows whose release is cut but the name still exists, and rows waiting for the next MAJOR
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-425450: /retro and /ipm: overdue and waiting deprecation rows

## TLDR

- **Type**: chore (SKILL.md edits plus a script call)
- **Problem**: nothing weekly notices a removal that was due but skipped (D8).
- **Solution**: one step in `retro/SKILL.md` and one in `ipm/SKILL.md` that run the checklist script in read-only mode and print the rows.

## Problem

- `retro` and `ipm` do not read `dev/DEPRECATIONS.md`; T20261215-206625 D8.

## Solution

- Add a read-only `release-checklist.sh --report` mode (rows overdue, rows waiting for a MAJOR) and call it from `/retro` (overdue) and `/ipm` (waiting).
- Alternatives rejected: a CI check for overdue rows (CI cannot know a release is being cut); a new routine (the two skills already run weekly).

## Test plan

- [ ] bats for `--report` output; skill-quality ratchet (`skill_score.py --check`) stays green after the SKILL.md edits.

## Done criteria

- [ ] `retro/SKILL.md` and `ipm/SKILL.md` name the step; checked by `skill_score.py --check dev/quality/skill-scores.json`.
- [ ] `--report` covered by `tests/release_checklist.bats`.

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.
