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
