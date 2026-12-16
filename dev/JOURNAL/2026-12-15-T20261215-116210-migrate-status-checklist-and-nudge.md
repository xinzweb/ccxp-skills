---
status: Done
scheduled: 2026-12-14
estimation: 1
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: status ends with the after-update checklist; the SessionStart nudge wording covers install steps
claimed_by:
claimed_role:
claimed_session:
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

- [x] `tests/migrate.bats`: nudge text, plural and singular, status checklist lines (tests 4 to 7, 10).

## Done criteria

- [x] Nudge text changed, proven by `tests/migrate.bats` (tests 4, 5, 10; `migrate/scripts/migrate.sh` `mg_nudge`).
- [x] `migrate/SKILL.md` (description, status argument, Important Notes) and `README.md:123` quote the new wording; `lint-docs.sh` reports 0 errors.
- [x] `migrate.sh status` prints the checklist, proven by `tests/migrate.bats` (tests 6, 7; `mg_checklist`).

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.

## Closed (2026-12-15)

- Shipped in this PR: `mg_nudge` now says `N upgrade step(s) due (titles): run /migrate`; `migrate.sh status` ends with the four-line owner checklist from `upgrades.md` section 6 (`mg_checklist`).
- Evidence: `tests/migrate.bats` 12/12 green (new tests 5 to 7, updated 4 and 10); `lint-docs.sh` 0 errors on README.md, migrate/SKILL.md, upgrades.md.
- Also: `upgrades.md` section 10 no longer lists the `/migrate status` checklist as still to come.
- Not touched: the `/migrate` apply flow, the hook stays read-only, no rename or removal of any skill, alias or command.
- Quality regression (design_score): the design was a one-pager sub-task (estimation 1) carved out of the umbrella design T20261215-206625, so it omits the code-only sections; it scored 82, 4 below the previous record, still above the 70 gate. shellcheck clean.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written first and seen red (4 to 7, 10), then green
- Verification (`ccxp-skills:verification-before-completion`): yes, bats and lint-docs run fresh before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: see the PR
