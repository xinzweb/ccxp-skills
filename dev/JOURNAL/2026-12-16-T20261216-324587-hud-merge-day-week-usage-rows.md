---
status: Done
estimation: 1
type: feature
source: this conversation, 2026-12-16 (owner request, job 1231)
related: T20261214-821921, T20261214-795038
description: HUD band: draw the DAY and WEEK usage windows on one row, separated by `||`, with a one-column glyph for `reset`
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-324587: HUD: merge the DAY and WEEK usage rows into one row

Design approved in-conversation 2026-12-16 (owner: "492, yes drive it"); the design below is the approved one, no design PR.

## Problem

- **Type**: feature
- Owner, 2026-12-16, verbatim: "for hub, can we merge DAY and WEEK in same row? to save some space for the HUD" ("hub" = HUD). Then: "L256, full, and using double || to separate DAY and WEEK, and also for \"reset\" using a emoji or something to save this \"reset\" 5 letters space." Then: "L271 file it".
- Today the `rate` cell draws two rows (`hud/README.md`, "Subscription limits lines (`rate`)"; builder `usageLines` / `usageLine` in `hud/model.ts`), about 61 columns each:

```text
DAY  ▁▂▃··   │ █████┃█░░░  70% │ reset 22:59 CST
WEEK ▁▂▃▃··· │ ████┃██░░░  70% │ reset 2026-12-18 13:55 CST
```

- Wanted: one row, the HUD one row shorter. Done looks like the merged full row for a typical pair of windows at most 80 columns, every narrower form fitting its stated width, tests green, README and HELP updated.

## Design (owner choices quoted, the rest proposed; decide the open points while designing)

- **Full form** (owner: "full", "double ||"): the two windows on one row, joined by ` || `, `reset` replaced by one glyph, the timezone abbreviation once at the end. Mock (owner's shape):

```text
DAY ▁▂▃··  ████┃█░░░░ 62% ↻22:59 || WEEK ▁▂▃▃··· ████░┃░░░░ 41% ↻12-18 13:55 CST
```

- The mock counts 80 columns; the same row with the existing right-aligned 4-column percent is 81, so the percent is unpadded in the merged row (the two windows no longer have to align under each other). Pin the exact spacing in the test, not only the width.
- Labels are `DAY` and `WEEK` followed by one space (the old padding to 5 existed only to align two rows).
- The existing `│` separators between strip, bar and percent are dropped in this form to fit; the bar, the pace tick `┃`, the strip and the percent keep their meaning (percent = share LEFT, as today).
- **Reset glyph** (owner: "using a emoji or something"): propose `↻` (U+21BB). It is one column everywhere: East Asian Width Neutral (`⏰` U+23F0 is Wide, two columns in most terminals, and `widthOf` in `hud/model.ts` counts `.length`, so a double-width glyph would overflow the row by one column per use). Record the final choice and why in the README. The glyph sits directly before the clock, no space (`↻22:59`).
- **Reset date**: DAY adds the date only when its reset is not today, WEEK always has it (both as today). Proposed format `MM-DD HH:MM` for both (the CI cell already uses `MM-DD`; a 7-day window never needs the year), not the ISO date of today's `formatResetClock`; decide in design whether that is a new `formatResetClock` mode or a second function, and keep the `withDate` rule.
  - Timezone: one abbreviation at the end of the row (after WEEK's clock; after DAY's when WEEK is not reported), from the same `Intl` rule as today.
- **Narrowing**: one row at every width, the widest form in which it fits; the row is never dropped (only an absurdly narrow terminal cuts it):

| Form | Example | About |
|---|---|---|
| full | the mock above | 80 columns |
| no strips | `DAY █████┃█░░░ 70% ↻22:59 \|\| WEEK ████┃██░░░ 70% ↻12-18 13:55 CST` | 66 |
| no percent bars, one fill glyph | `DAY █ 70% ↻22:59 \|\| WEEK █ 70% ↻12-18 13:55 CST` | 47 |
| percent only | `DAY 70% \|\| WEEK 70%` | 19 |

- Strips drop first (owner: take the widest that fits). The widths above are for a typical pair (today's DAY reset, a 2-digit percent, a 3-letter zone); the worst case (date on DAY, `100%`, `GMT+5:30`) is about 10 columns wider and simply takes the next form. The Done check is the typical pair.
- The `form 2 / 3` rules for a window with no reset time (`DAY 58% left`) stay: that window has no glyph, strip or tick, and the other still gets its form.
- **One window only** (the engine reports one, or one has passed): show just that one, same forms, no `||`.
- **Unchanged**: colour tone per window (`usageTone`: red, amber, green, on the bar fill and the percent), the pace tick rule, the `runs out in` text rule, the `NO_COLOR` fill glyphs (`▓▒█`, the `plain` text of the fill segment), the strip logs and cells.
- **`/hud details`** (the SESSION section): default is unchanged, two aligned rows with the word `reset` and `runs out in 28m` after a red line (a merged row has no clean place for two `runs out in` texts, and the section has room). Switch details to the merged form only if the design finds the label, both windows and the `runs out` text fit; say which in the README.

## Where

- `hud/model.ts`: `USAGE_LABEL`, `UsageForm`, `usageLine`, `usageLines` (the band caller is at the `rate` field push in `bandRows`, the details caller in the SESSION section; `usageLines(..., details)` must keep the two-row output for details); `formatResetClock` for the date format.
- `hud/README.md` ("Subscription limits lines": the two example blocks, the `Layout:` bullet, the forms table, the narrowing bullet, the `fields` row text "on two lines of their own", the "Modes and layout" mentions of "the `DAY` and `WEEK` usage rows", and the SESSION row in the details table); `hud/HELP.md` (the `rate` examples near lines 126-137 and the sentence about both lines shrinking together).
- Tests that pin the strings: `hud/pure.test.ts` (the block "the two usage lines, DAY and WEEK, with aligned columns", around lines 1106-1260, plus the `rows(...)` width checks near line 474), `hud/hooks.test.tsx` (line 323 onward: the `/^DAY  $/` and `/^WEEK $/` label matchers and the `reset` regex). No bats test pins these strings (checked with grep for the strings `reset` and `DAY`).

## Done criteria

- The merged full row for a typical pair of windows is at most 80 columns; each narrower form fits the width it is chosen for (test every form at its boundary width).
- Tests cover: both windows, one window, a window with no reset time, WEEK with the date and DAY with and without it, red, amber and green tone per window, `NO_COLOR` glyphs, and `/hud details` still drawing its rows.
- `hud/README.md` and `hud/HELP.md` updated (mock rows, the glyph decision and why, the narrowing table); the HUD tests pass (`bun test hud/` or the repo's HUD test command) and the repo lint gates are green.
- Release-notes line to note in the PR (release nothing under this task): "HUD: the DAY and WEEK usage rows are now one row (`DAY ... || WEEK ...`), with `↻` in place of `reset`; `/hud details` is unchanged."

## Closed (2026-12-16)

- Shipped in PR #606 (feat(hud): DAY and WEEK usage windows on one row with ↻). No release, tag or version bump under this task.
- Decisions: reset glyph `↻` (U+21BB, one column; `⏰` is two in `fill.ts`); single spaces, unpadded percent; reset time `MM-DD HH:MM` through a new `formatResetShort` (`formatResetClock` keeps its output for details); zone once, after the last clock; `/hud details` keeps its two aligned rows (its README row says so).
- The task text said `widthOf` counts `.length`: stale. `widthOf` uses `displayWidth` for non-ASCII since #599 and #603, so `↻` is counted as one column by the real helper.
- Done criteria, each mapped:
  - Full row at most 80 columns: `pure.test.ts` "usage row: the typical full row ... at most 80 columns" (79 measured); each form held at its boundary: "narrowing takes the row through the four forms" and "usage cell at local HH:MM" (4 clocks).
  - Both windows, one window, no reset time, date rules, tone, `NO_COLOR`, details: the other `usage row:` tests in `pure.test.ts`, the `usage cell` tests in `hooks.test.tsx`, and the unchanged `details: DAY and WEEK are their own rows` test.
  - README and HELP updated; `claude plugin test .` 359 pass, `bats tests/hud_help.bats` ok, markdownlint 0 errors.
- Quality probe: 7 files, no regression.
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - tests rewritten alongside the code (the behaviour change was designed by the owner; tests pin the exact strings)
- Verification (`ccxp-skills:verification-before-completion`): yes - fresh test run before the PR; /address-pr gates for the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no - did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR review comments
