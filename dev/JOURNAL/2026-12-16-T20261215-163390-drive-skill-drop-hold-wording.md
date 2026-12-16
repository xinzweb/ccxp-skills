---
status: Done
scheduled: 2026-12-14
estimation: 1
source: follow-up of T20261215-333055 (S4 of T20261215-188784), found while removing the hold surface
related: T20261215-188784, T20261215-333055
type: chore
description: drive/SKILL.md still says the autopilot records a hold and that the tier cursor and holds chose the id; the autopilot keeps no holds since S4
claimed_by:
claimed_role:
claimed_session:
---

# T20261215-163390: drive/SKILL.md: replace the two stale hold sentences with the scanner wording

## TLDR

- **Type**: chore (docs)
- **Problem**: `drive/SKILL.md` line 26 ("the id its tier cursor and holds chose") and line 38 ("the dispatcher records a hold for a task that did not advance and passes over it until the release condition is met (`autopilot/SKILL.md` Phase 3 and 4)") describe the old hold list, which `T20261215-333055` removed
- **Solution**: say that `/autopilot` dispatches the id its scanner chose (`next-visit`, the readiness script and `probe-decision`) and records the visit; nothing in the task file, no skip list

## Problem

- Verified by `grep -n "hold" drive/SKILL.md` on `main` after `T20261215-333055`: lines 26 and 38 still name holds; `autopilot/SKILL.md` and `autopilot/parallel.md` no longer do.
- Left alone in that task on purpose: its brief kept `/drive` out of scope.

## Solution

- Line 26: "the id its tier cursor and holds chose" becomes "the id its scanner chose (`autopilot/parallel.md`, "The scanner loop")".
- Line 38: the dispatcher "records the visit" (a stalled visit is a record, never a skip list); keep the pointer to `autopilot/SKILL.md` Phase 3 and 4.
- Alternatives rejected: leave it (the next reader of `/drive` is told a hold list exists that no longer does); rewrite the whole gated-tasks paragraph (not needed for the two wrong sentences).

## Test plan

- [x] `grep -n -iE "hold" drive/SKILL.md` shows no sentence about autopilot holds; `bats tests/drive.bats` passes.

## Done criteria

- [x] No autopilot hold wording in `/drive`: `grep -n -iE "records a hold|and holds chose" drive/SKILL.md` is empty.
- [x] `claude plugin validate .` shows zero warnings.

## Closed (2026-12-16)

- Shipped in PR #573 (claim PR #572): `drive/SKILL.md` lines 26 and 38 now carry the scanner wording; a third stale sentence (the owner-only stop's "records a `needs-human` hold") is fixed the same way, since the test plan's `grep -i hold` flagged it.
- Met: `grep -n -iE "records a hold|and holds chose" drive/SKILL.md` is empty; `tests/drive.bats` and `tests/skill_review_regressions.bats` pass; `claude plugin validate .` passes with no warnings; the skill score ratchet is at baseline; the file is not longer than before (732 lines, 86382 bytes).
- Quality probe: skipped, docs-class change.
- External/unverified: none. Follow-up tasks: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and 7.0 checks run by hand (greps, bats, validate)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, both independent reviews were clean bills
