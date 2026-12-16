---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: found while merging PR 534 (T20261215-206625): hud-ts was red on main itself
related: T20261215-384299
type: bug
description: the HUD usage-cell test fails whenever the 5-hour reset falls after midnight, because the reset clock gains a date prefix and the strip no longer fits
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-376146: HUD usage-cell test fails every day from 22:48 to 24:00 in the runner's time zone

## TLDR

- **Type**: bug (a test that depends on the wall clock)
- **Problem**: `usage cell: wide band shows strip, bar and percent...` (`hud/hooks.test.tsx:398`) fails in CI between 22:48 and 24:00 UTC and passes after midnight.
- **Solution**: pin the clock in the fixture (`USAGE_80`, `hud/hooks.test.tsx:342`) so the reset never crosses midnight, or assert the strip without depending on the clock text.

## Problem

- The fixture sets the 5-hour reset to now plus 4320 s (`hud/hooks.test.tsx:343`); from 22:48 the reset is after midnight, so `formatResetClock` (`hud/model.ts:514-526`, called from `usageLine` at `hud/model.ts:651`) prepends an ISO date (`2026-12-17 13:55 CST`, 11 more characters) and the wide form no longer shows the strip (assumed: the failing width was not re-run locally, only the clock dependence was bisected).
- Evidence: `gh run list --workflow tests`: main at 22:21 UTC green, the same commit and an older one red at 22:50, 23:14, 23:28 and 23:32, green at 00:02 on rerun; locally the test passes at any time in the day (verified at 22:56 and 23:01 UTC).
- Impact: any docs-only PR that touches `**/SKILL.md` triggers `tests.yml` and goes red for 70 minutes a day; the merge gate then waits.

## Solution

- Fix the fixture clock (inject `nowMs` into the band render or choose a reset offset relative to the day) and add a second case just before midnight.
- Alternatives rejected: skipping the test near midnight (hides the real width regression it guards); widening the band to 220 columns (masks the clock dependence).

## Test plan

- [ ] Run the usage-cell tests with the system clock at 23:30 UTC (a clock-injected case) and at 12:00: both green.

## Done criteria

- [ ] `hud-ts` is green at any time of day, proven by the injected-clock case in `hud/hooks.test.tsx`.
