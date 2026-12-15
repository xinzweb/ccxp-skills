---
status: Done
scheduled: 2026-12-07
estimation: 1
type: bug
source: CI on PR #429 (runs 49424975100 and 49425451892, 2026-12-15 00:00 and 00:03 UTC)
related: [T20261214-240060]
description: Three hud/pure.test.ts cases fail in the first five minutes after midnight because last_input_at falls on the previous day
claimed_by:
claimed_role:
---

# T20261214-106261: HUD tests fail just after midnight

## TLDR

- **Type**: bug
- **Problem**: HUD tests fail for the first minutes after local midnight, so `hud-ts` goes red on unrelated PRs.
- **Solution**: pin the test clock to a fixed local noon, and pass the injected clock to the band's `lastat` cell.

## Problem

- `hud-ts` failed with 3 of 329 tests on two runs started just after 00:00 UTC (CI on PR #429, runs 49424975100 and 49425451892); the run at 23:51 UTC passed.
- Reproduced on `main` (`bba9eef7` era code) with every `Date.now()` in `hud/*.ts*` replaced, in a scratch copy, by local 2026-10-27 00:02: 326 pass, 3 fail.
  - `details: sections in order` gets `you Oct 26 23:57 (5m ago)` where the marker expects `you HH:MM`.
  - `details is a superset of the band`: `/hud details lacks the "lastat" cell`.
  - `details sections: every cell of the old details-on output ...`: `old cell "you" missing from SESSION at 400 columns`.

## Context

- Environment: `claude plugin test .`, run by the `hud-ts` job in `.github/workflows/tests.yml`.
- `formatStamp` (`hud/model.ts:758`) renders `HH:MM` for today and `Mon D HH:MM` otherwise, which is correct behaviour.

## Root cause

- `hud/pure.test.ts:685` takes `DETAIL_NOW` from the real clock and `fullSnap` sets `last_input_at` 300 seconds earlier, which before 00:05 is yesterday (verified by the run above).
- `hud/pure.test.ts:11` takes `NOW` the same way, and `bandRows` calls without a clock read the real one again, so a run that crosses midnight has the same shape.
- Product side: `itemFor`, case `lastat` (`hud/model.ts:1202`), calls `formatStamp(at)` without its `nowMs`, so a test cannot pin the band's `lastat` cell.
- Git archaeology:
  - the call dates from `7761ad28` (2026-10-24, which added `lastat`), before `itemFor` had a clock;
  - `15bd021e` (2026-11-04) added `nowMs` to `itemFor` and left this call: an oversight;
  - the fixtures date from `6e809fae` (2026-10-27, `NOW`) and `70145ed5` (2026-10-28, `DETAIL_NOW`; `043756ce` only rounded it to whole seconds).

## Solution

- `hud/model.ts`: `formatStamp(at, nowMs)` in the `lastat` case. No production change: `hud/render.tsx` passes no clock, so the default `Date.now()` still applies.
- `hud/pure.test.ts`:
  - `NOW` is a fixed local noon (2026-10-27), and `DETAIL_NOW` is `NOW * 1000`;
  - local `bandRows` and `detailRows` wrappers default the clock to `NOW * 1000`, so those calls never read the real clock.
- New case: a fixed `now` of local 00:02 with input 300 seconds earlier renders `you Oct 26 23:57` on purpose, in the band and in details.
- Left on the real clock: the `compactLine` cases (`compactLine` takes no clock; their assertions do not depend on the time) and `hud/hooks.test.tsx` (asserts `(3m ago)`, never `you HH:MM`; it passed in the 00:02 run).
- Rejected:
  - loosening the markers to accept either form: the test would stop checking the today form;
  - `last_input_at: NOW` with no offset: still crosses midnight mid-run, and drops the `(5m ago)` check;
  - a CI retry or skip: owner decision d220 (fix the cause);
  - stubbing `Date.now`: it is read-only in the plugin test runtime (`Attempted to assign to readonly property`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | 758-764, 1202 | `formatStamp`; the `lastat` call without a clock |
| `hud/pure.test.ts` | 11, 416, 685-711, 735, 2201 | real-clock fixtures and the markers that miss |
| `hud/hooks.test.tsx` | 446 | real-clock fixture, date-independent assertions |

## Test plan

- [x] Red first: with the pinned fixtures and before the `model.ts` fix, `claude plugin test .` fails on the band `lastat` cell.
- [x] `claude plugin test .` passes on the branch.
- [x] In a scratch copy with `Date.now()` replaced by 00:02, by 23:59 and by a far date, `claude plugin test` passes.
- [x] CI `hud-ts` is green on the PR.

## Done criteria

- [x] The fixtures pin their clock, so the result does not depend on the time of day: `hud/pure.test.ts` `NOW` / `DETAIL_NOW`, shown by the substituted-clock runs.
- [x] A case renders the previous-day form on purpose with a fixed `now`: new test in `hud/pure.test.ts`.
- [x] The band's `lastat` cell honours the injected clock: `hud/model.ts` `lastat` case, shown by the red-then-green run.

## Closed (2026-12-14)

- Shipped in PR #432 (claim #430, design #431); all 11 CI checks passed, `hud-ts` included.
- Red first: 325 pass / 5 fail with the pinned fixtures; after the `hud/model.ts` change 330 pass, also with `Date.now()` substituted by 00:02, 23:59, 2031 and 2020.
- On `main` after the merge: `claude plugin test .` 330 pass, 0 fail.
- Known limit: the new case's band assertion does not fail without the `model.ts` change (its date is in the past); the `you HH:MM` markers guard it.
- Quality probe: no regression to explain; it does not measure TypeScript.
- Follow-up filed: T20261214-387988 (the ledger bats tests write into the running session's profile).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6; the claim, design and close PRs through `/address-pr`
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no; the design review's three corrections were checked against git and applied, the code review's two nits left with a reason on PR #432
