---
status: Done
scheduled: 2026-12-14
estimation: 1
source: found while merging PR 534 (T20261215-206625): hud-ts was red on main itself
related: T20261215-384299
type: bug
description: the HUD usage-cell test fails whenever the 5-hour reset falls after midnight, because the reset clock gains a date prefix and the 45-column form no longer keeps the bar
claimed_by:
claimed_role:
claimed_session:
---

# T20261215-376146: HUD usage-cell test fails every day from 22:48 to 24:00 in the runner's time zone

## TLDR

- **Type**: bug (a test that depends on the wall clock)
- **Problem**: `usage cell: wide band shows strip, bar and percent...` (`hud/hooks.test.tsx:398`) fails in CI between 22:48 and 24:00 UTC and passes after midnight.
- **Solution**: the engine reads the real clock, so the test cannot freeze it: the width check adds the extra columns of the fixture's own reset clock (`resetExtra`), and fixed-clock cases pin the same walk at 12:00, 22:50, 23:30 and 00:10.

## Problem

- The fixture sets the 5-hour reset to now plus 4320 s (`hud/hooks.test.tsx:343`); from 22:48 the reset is after midnight, so `formatResetClock` (`hud/model.ts:514-526`, called from `usageLine` at `hud/model.ts:651`) prepends an ISO date (`2026-12-17 13:55 CST`, 11 more characters) and the 45-column check (bar kept, strip dropped) no longer holds. Corrected at close (verified, injected clocks): the strip still fits at 200 columns; the broken assertion is the mid width, form 1 (49 columns with the date) needs more than 45.
- Evidence: `gh run list --workflow tests`: main at 22:21 UTC green, the same commit and an older one red at 22:50, 23:14, 23:28 and 23:32, green at 00:02 on rerun; locally the test passes at any time in the day (verified at 22:56 and 23:01 UTC).
- Impact: any docs-only PR that touches `**/SKILL.md` triggers `tests.yml` and goes red for 70 minutes a day; the merge gate then waits.

## Solution

- Product code unchanged. The engine renders with the real clock in its own module (`hud/model.ts` `bandRows`, default `Date.now()`); replacing `Date` in the test file does not reach it (probe: the engine dropped a window whose reset it saw as past), so injecting the clock into the hooks test is not possible without a product change.
- `hud/hooks.test.tsx`: `resetExtra(reset)` (11 columns when the reset clock is dated, else 0) is added to the mid width; a second case with a reset 30 hours out always takes the dated branch.
- `hud/pure.test.ts`: `usage cell at local HH:MM` runs the walk with an injected `nowMs` at 12:00, 22:50, 23:30 and 00:10, and pins that width 45 loses the bar once the clock is dated.
- Alternatives rejected: skipping the test near midnight (hides the width regression it guards); widening the band to 220 columns (masks the clock dependence); making the engine take its clock from `$.clock.now()` (a product change, out of scope).

## Test plan

- [x] `claude plugin test .`: 340 pass (335 before), local zone America/Chicago.
- [x] `pure.test.ts` with `Date` faked to local 22:50, 23:30 and 00:10 (a throwaway shim imported first, then removed): 340 pass at each; the hooks file runs on the real clock, the engine's own, by design.
- [x] Before the fix, the failure reproduces by rendering at 22:50 and 23:30 with injected clocks: width 45 has no bar (the pinned assertion).

## Done criteria

- [x] `hud-ts` is green at any time of day: the mid width follows the reset clock (`hud/hooks.test.tsx:350` `resetExtra`, used at the mid mount) and the dated branch is covered at any hour (`hud/hooks.test.tsx:431` case); the injected-clock cases are `hud/pure.test.ts:465-481` (12:00, 22:50, 23:30, 00:10).
- [x] Other now-plus-N tests checked: the bats suites use injected or epoch-only clocks (no local-day text); `pure.test.ts` compactLine (`Date.now()`) shows no clock text; nothing to fix or file.

## Closed (2026-12-15)

- Shipped in PR #540 (fix), claim PR #539; checks: all green incl. `hud-ts` and 4 bats shards.
- Met: both done criteria; the 22:48 to 24:00 window is covered by construction. The wall-clock proof for the hooks file itself is by the dated-branch case and `resetExtra`: the engine clock cannot be faked from a test, so the real hours 22:48 to 24:00 are the one thing only CI can show; the next red `hud-ts` in that window would reopen this.
- Quality probe: skipped; it measures shell scripts only and a TypeScript-only change records zeros (a false collapse), so the record was dropped from the PR.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, test-only change; the failure was reproduced with injected clocks first
- Verification (`ccxp-skills:verification-before-completion`): yes, suite and faked-clock runs before the PR and at close
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): yes, hypothesis check (engine realm vs test realm clock) with probes
- Receiving code review (`superpowers:receiving-code-review`): yes, 1 finding fixed (probe record), README nits taken
