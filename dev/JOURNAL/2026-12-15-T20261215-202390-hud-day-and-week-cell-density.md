---
status: Done
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d251), relayed by bus note, 2026-12-15
related: T20261214-821921
type: feature
description: HUD - DAY window at 1 cell per hour, WEEK window at 1 cell per day
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261215-202390: HUD DAY and WEEK cell density

## Problem

- **Type**: feature
- Relayed through the work session (owner's request in the work profile, d251). Owner, verbatim: "for ccxp hud, another question, can we reduce the number of cells for DAY and WEEK? for DAY, I just want 1 cell per hour, and for WEEK i want 1 cell per day."
- Pointer: `hud/scripts/hud-rate-cache.sh` logs the day window at `_HRC_SLOT_SEC=900` (15 minutes) and the week window at `_HRC_WEEK_SLOT_SEC=3600` (1 hour), added by `T20261214-821921`.
- Ask: render DAY at 1 cell per hour and WEEK at 1 cell per day. Aggregate the finer samples per bucket (last or max per bucket: the designer's call); whether to sample at the coarser step too is also the designer's call.
- Done looks like: the DAY strip shows 5 hourly cells (the 24 first written here assumed a 24-hour window; there is none, see Context) and the WEEK strip 7 daily cells in the band and in `/hud details`, from the existing log without losing history.
- Needs: README update and tests (`tests/` bats for the cache, the HUD model tests for the strips).

## TLDR

- **Type**: feature
- **Problem**: the DAY strip has 20 cells of 15 minutes and the WEEK strip 21 cells of 8 hours; the owner wants 1 cell per hour and 1 cell per day.
- **Solution**: change only the strip cell lengths in `hud/model.ts` (DAY 3600 s, WEEK 86400 s); keep the logs and their sampling as they are, so no history is lost and `hud/scripts/hud-rate-cache.sh` is untouched.
- **Judgement call**: `DAY` is the 5-hour window, so it gets 5 hourly cells, not the 24 the Problem text says; WEEK gets 7 daily cells.

## Context

- The strips exist since `T20261214-795038` (DAY) and `T20261214-821921` (WEEK); `usageStrip` (`hud/model.ts:588`) puts each log sample in the cell containing its slot start, a later sample overwriting an earlier one in the same cell.
- Cell length and log slot length are already separate constants for WEEK (`RATE_WEEK_CELL_SEC` 8 h, `RATE_WEEK_SLOT_SEC` 1 h, `hud/model.ts:576-578`); for DAY one constant, `RATE_SLOT_SEC` (900 s, `hud/model.ts:574`), is both the log slot and the cell.
- The label `DAY` belongs to the `five_hour` window (`USAGE_LABEL`, `hud/model.ts:627`; `RATE_WINDOW_SEC` is `5 * 3600`, `hud/model.ts:463`), verified. The Problem text's "24 hourly cells" assumed a 24-hour window; no such window exists.
- The strip column is padded to the 21-cell week strip (`STRIP_COLUMNS`, `hud/model.ts:629`), so both lines stay aligned; with 7 cells it becomes 7.

## Solution

- `hud/model.ts`: add `RATE_CELL_SEC = 3600` (DAY cell); keep `RATE_SLOT_SEC = 900` as the log slot only; `RATE_WEEK_CELL_SEC = 86400`. `usageStrip` takes the cell length from the window (5 cells for DAY, 7 for WEEK); `STRIP_COLUMNS` follows (7). The cell rule stays "last sample wins": within one window usage only grows, so the last sample of an hour or day is also its maximum.
- Staleness: a past cell shows the last logged sample of its span, which can lag the cell end by up to one log slot (15 minutes DAY, 1 hour WEEK); accepted, the current cell is drawn from the live reading.
- Logging stays at 15 minutes (DAY) and 1 hour (WEEK): finer samples keep the last-in-cell value close to the end of the cell and cost nothing; existing logs are read as before, so no history is lost and no migration is needed.
- Docs, all to say 5 hourly and 7 daily cells: `hud/README.md` (examples 291-302, layout and strip lines 305-306, 323, log section 342-346 with a note that one cell now covers several log slots, 368-369), `hud/HELP.md` (examples 126-137, strip line 140), and the doc comments in `hud/model.ts:573-584` and `:628`.
- Alternatives rejected:
  - Max per cell: equal to last within one window (usage only grows), but a sample of an older, higher window pulled into cell 0 by the straddling-slot rule (`hud/model.ts:599`) would beat the newer window's lower samples; last wins lets the newer one overwrite it and is the existing rule.
  - Sampling the logs at 1 hour and 1 day: coarser logs, the end of a cell would be up to a day stale, and it needs a log migration; rejected.
  - 24 hourly cells for DAY: no 24-hour window exists, so cells past hour 5 would be permanently empty; rejected.

## Test plan

- [x] Unit (`hud/pure.test.ts`): `usageStrip` for DAY gives 5 cells (glyph boundaries, gaps, window edges, straddling slot, later sample wins), for WEEK 7 cells.
- [x] Unit: rewrite the strip tests that pin 15-minute or 8-hour spacing in `hud/pure.test.ts`: the DAY cases (1022-1045: 20-character strings at 1027-1029, 1035, 1037, spacing at 1030), the fixtures `usageSnap`, `lv`, `weekSnap` (1066-1088), the `{20,21}` regexes (1103, 1158), the pinned strip strings (1114-1137, 1178, 1199-1200, 1235-1236) and the week test (1249-1259: title, strings 1254-1255, the `28800 * i` helper).
- [x] Unit: the same for `hud/hooks.test.tsx` (333-411): 20 and 21 character strings, the `{20}` regexes, the `900 * i` and `28800 * i` fixtures.
- [x] Unit: band and details lines keep their column alignment, and the width-form narrowing test (1172-1190, derived from the widest form) passes with the 7-column strip.
- [x] Local: `bats tests/hud_rate_cache.bats tests/hud_rate_history.bats` still pass unchanged (the cache is untouched), and the HUD vitest/bun suite passes.
- [x] CI: all required checks green on the PR.

## Done criteria

- [x] DAY strip is 5 hourly cells, WEEK strip 7 daily cells, in the band and in `/hud details`: `hud/pure.test.ts` (`usageStrip` tests, usage line tests).
- [x] Existing logs are read unchanged, no history lost: `tests/hud_rate_history.bats` unchanged and green.
- [x] README and HELP describe the new density: `hud/README.md` strip and logs sections, `hud/HELP.md:140`.

## Root cause

- Not a defect: the 15-minute and 8-hour cell lengths were chosen when the strips were added (`bf3c40a0`, `61a9a4fe`); the owner now wants a coarser view.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | `570-657` | strip constants, `usageStrip`, `STRIP_COLUMNS`, `usageLine` |
| `hud/pure.test.ts` | `1022-1045`, `1066-1259` | strip tests, fixtures and pinned strings for DAY and WEEK |
| `hud/hooks.test.tsx` | `333-411` | strip and band width tests with pinned strips |
| `hud/README.md` | `291-346`, `368-369` | strip examples, layout and log description |
| `hud/HELP.md` | `126-140` | strip examples and help line |
| `hud/scripts/hud-rate-cache.sh` | `1-30` | log writer, header comment only if at all |

## Closed (2026-12-15)

- Shipped in **PR #515** (design in PR #513, claim in PR #505).
- Met: DAY strip is 5 hourly cells and WEEK 7 daily cells (`hud/pure.test.ts` strip and usage line tests, `hud/hooks.test.tsx`); logs unchanged (`tests/hud_rate_history.bats`, `tests/hud_rate_cache.bats` green); README and HELP updated.
- Judgement call recorded: DAY is the 5-hour window, so 5 cells, not the 24 the Problem text assumed; the sampling step was left at 15 minutes and 1 hour.
- Quality probe: 5 files, shellcheck clean, other scanners not installed, no regression.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, strip tests were rewritten together with the change and run against the runner (code-class, behaviour covered by the rewritten unit tests)
- Verification (`ccxp-skills:verification-before-completion`): yes, evidence gathered before the PR (HUD suite 334 pass, bats suites green)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, three design review rounds on PR #513 answered by fixes or a stated pushback
