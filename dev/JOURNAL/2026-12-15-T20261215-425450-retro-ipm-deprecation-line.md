---
status: Done
scheduled: 2026-12-14
estimation: 1
depends_on: [T20261215-215382]
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: chore
description: the weekly review lists rows whose release is cut but the name still exists, and rows waiting for the next MAJOR
claimed_by:
claimed_role:
claimed_session:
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

- [x] bats for `--report` output; skill-quality ratchet (`skill_score.py --check`) stays green after the SKILL.md edits.

## Done criteria

- [x] `retro/SKILL.md` and `ipm/SKILL.md` name the step; checked by `skill_score.py --check dev/quality/skill-scores.json`.
- [x] `--report` covered by `tests/release_checklist.bats`.

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.

## Closed (2026-12-15)

- Shipped in PR #552: `release-checklist.sh --report` (read-only, exit 0; `Overdue`, `Waiting for a MAJOR`, `Registry problems` against the latest release tag), `/retro` Phase 4h and `/ipm` step 2 as one-line script pointers, a sentence each in `upgrades.md` and `migrate/SKILL.md`.
- Met: `tests/release_checklist.bats` has 9 `--report` cases (34 pass); `skill_score.py --check` shows 67 skills at or above baseline (retro 75, ipm 82, unchanged).
- Quality regression (max_fn_lines,file_loc): the probe compares against the previous record, which covered a smaller file set; the long function is the existing `rc_check`, and the new `rc_report` (about 60 lines) reuses `rc_rows`, `rc_tags` and `rc_vnum` rather than a second parser.
- Not touched: the owner's three policy questions (rename, window, removal timing); no row removed or re-dated.
- Known and accepted: a `next MAJOR` row whose `since` is the release just before the MAJOR reads Overdue here and Too early at the gate; both lead to remove or re-date.
- Flaky CI seen: `tests/labrun_rca.bats` test 569 failed once on shard 2 and passed on rerun; no file of that test was touched.
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written right after the script; review-found gap got its test with the fix
- Verification (`ccxp-skills:verification-before-completion`): yes — pre-PR checks and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes — /address-pr step d, one finding fixed, minor notes accepted
