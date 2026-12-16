---
status: In Progress
estimation: 1
source: owner request via bus session job 1251, 2026-12-16
related: T20261216-270759
description: details WORK row uses emoji for jobs, parked, threads and finished
claimed_by: cc1-9f320372:2145e919bcf16a26
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-188981: HUD WORK row: emoji for jobs, parked, threads and finished

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: the WORK row spells everything out (`WORKING (2) │ parked 2 │ threads 2 waiting · 5 open · 1 parked │ last 24h: ...`) and is long.
- **Solution**: the owner's emoji form `WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✅ 23/24h ▲ AVG(28d) = 10.3/day`, with two narrower finished forms.
- Design approved in conversation 2026-12-16 (the owner's target string is the spec).

## Problem

- **Type**: feature
- Owner, verbatim: "hud, WORK row, you can also use emojis for \"parked\", \"threads\", thoughts?"
- Owner, verbatim: "\" last 24h: 23 tasks finished ▲ / 28d average 10.3/day\" --> \"(emoji finished) 23/24h ▲ | AVG(28d) = 10.3/day\""
- Proposal made: `WORK  READY · 3 total · 💤0 · 🧵 🙋2 📂5 💤1 · ✅ 23/24h ▲ | AVG(28d) = 10.3/day`.
- Owner, verbatim: "L482, can you replace 💤 with a parking lot sign?"
- Final target, replacing the proposal: "WORKING (emoji work) 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✅ 23/24h ▲ AVG(28d) = 10.3/day"
- Evidence: `hud/model.ts` `jobCells` (~1765), `threadSegs` (~69), `jobStatsSegs` (~1016); today the row reads `WORKING (2) │ parked 2 │ threads 2 waiting · 5 open · 1 parked │ last 24h: 8 tasks finished ▲ / 28d average 5.2/day`.
- Spec:
  - Jobs `WORKING 🔨 3`; `READY` while idle with the 🔨 count dropped; state colours kept; parked `🅿️ 2`, dim at 0.
  - ` | ` between the jobs, threads and finished groups; profile total cell kept right after the jobs group.
  - Threads `threads 🙋2 📂5 🅿️1` (🙋 yellow, zero parts hidden, none when no threads).
  - Finished `✅ 23/24h ▲ AVG(28d) = 10.3/day`; narrow `✅23▲ AVG 10.3/d`, then `✅23▲`; window label stays dynamic.
  - 🅿️ (U+1F17F + U+FE0F) counts as 2 columns; reuse the memoised width code from T20261216-270759; tests for the full row, each narrow step and the width bound in `hud/pure.test.ts`.
  - Update the WORK legend in `hud/README.md` and `hud/HELP.md`; the PR body notes that tmux may count 🅿️ as 1 column (fallback: plain `P`).
- Out of scope: T20261216-324587 (DAY and WEEK on one row); the one-row band's `WORKING (N)` cell.

## Context

- The details view builds each section from cells joined by ` │ ` (`sectionRows`, `hud/model.ts`); the WORK cells were `state`, `jobstotal`, `parked`, `threads`, `jobs24`.
- Width code from T20261216-270759: `textWidth` is memoised; `displayWidth` (`hud/fill.ts`) already counts a symbol plus U+FE0F as two columns, but the wrap and the tail cut counted per code point, so `🅿️` read as one column there (verified by reading `wrapSegs` and `cutTail`).

## Solution

- `hud/model.ts`:
  - `jobsGroupSegs`: `WORKING 🔨 N` (yellow) or `READY` (green), then `🅿️ N` (dim at 0).
  - `threadSegs`: `threads 🙋2 📂5 🅿️1`, 🙋 yellow, zero parts hidden.
  - `jobStatsVariants`: `✅ 23/24h ▲ AVG(28d) = 10.3/day`, `✅23▲ AVG 10.3/d`, `✅23▲`.
  - The WORK row picks the fullest variant that takes the fewest lines; `sectionRows` takes the separator (` | ` here, ` │ ` elsewhere).
  - `wrapSegs` and `cutTail` count columns through `cells()` (exported from `hud/fill.ts`), so `🅿️` is two columns everywhere.
- Docs: `hud/README.md` and `hud/HELP.md` explain each glyph.
- Alternatives rejected:
  - A config switch for a plain `P` instead of `🅿️`: not asked for; tmux may draw 🅿️ one column wide, the fallback is documented in the PR.
  - Changing the one-row band's `WORKING (N)` cell: the owner named the WORK row only.
  - Narrowing the jobs and threads groups too: the owner gave narrow forms for the finished group only; further narrowing wraps.

## Repo file references

| File | Purpose |
|---|---|
| `hud/model.ts` | WORK row groups, variants, separator, wrap and cut width |
| `hud/fill.ts` | `cells` exported |
| `hud/pure.test.ts`, `hud/hooks.test.tsx` | full row, each narrow step, width bound, updated old expectations |
| `tests/hud_model_refs.bats` | structure pin follows the new WORK call |
| `hud/README.md`, `hud/HELP.md` | WORK legend |

## Test plan

- [x] `hud/pure.test.ts`: full row, idle row, profile total position, each narrow step, no threads/no stats, no line wider than the terminal from 22 to 120 columns, `🅿️` is two columns.
- [x] `claude plugin test .` and the hud bats files green.
- [ ] CI green.

## Done criteria

- [x] Row reads `WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✅ 23/24h ▲ AVG(28d) = 10.3/day`: `hud/pure.test.ts` "WORK row: the owner target at full width".
- [x] Narrow forms `✅23▲ AVG 10.3/d`, `✅23▲`: `hud/pure.test.ts` "WORK row: narrow steps".
- [x] Never wider than the terminal: `hud/pure.test.ts` "WORK row: no line is ever wider than the terminal".
- [x] Legend explains each glyph: `hud/README.md` WORK row, `hud/HELP.md` jobs topic and WORK line.
