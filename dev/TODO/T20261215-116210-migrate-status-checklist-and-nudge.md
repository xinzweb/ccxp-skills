---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: status ends with the after-update checklist; the SessionStart nudge wording covers install steps
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-116210: /migrate status prints the owner checklist; nudge says upgrade steps due

## TLDR

- **Type**: feature (code: migrate.sh output, tests, docs)
- **Problem**: the nudge says "legacy data found", which does not fit an install step; `/migrate status` shows rows only (D5, D6).
- **Solution**: nudge reads "N upgrade steps due (titles): run /migrate"; `status` prints the four-line owner checklist.

## Problem

- `migrate/scripts/migrate.sh:44-51` (`mg_nudge`) builds the "legacy data found" text; `tests/migrate.bats:87,104` assert it; `migrate/SKILL.md:60` and `README.md:123` quote it.

## Solution

- Change the wording in `mg_nudge`; update the two bats assertions, `migrate/SKILL.md` (description and line 60) and `README.md:123`.
- `mg_status` appends the checklist from `upgrades.md` section 6 (update, reload, `/migrate`, read the notes).
- Alternatives rejected: keeping the old wording until the first install unit (two edits to the same strings later); a second nudge for install steps (two mechanisms).

## Test plan

- [ ] `tests/migrate.bats`: nudge text, plural and singular, status checklist lines.

## Done criteria

- [ ] Nudge text changed, proven by `tests/migrate.bats`.
- [ ] `migrate/SKILL.md` and `README.md` quote the new wording; `lint-docs.sh` passes.
- [ ] `migrate.sh status` prints the checklist, proven by `tests/migrate.bats`.

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.
