---
status: Done
estimation: 1
source: /distill apply 2026-12-10 (job 1921), decisions d169 d190 d191
description: HUD limit row shows % left, runout and reset with tz; drop old max stats and next-loop info
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261210-153806: HUD limit row (runout, reset) and drop old stats and next-loop info

## Problem

- **Type**: feature
- Three HUD decisions grouped into one task (same file set under `hud/`), converting owner decisions d169, d190, d191 from the decisions log into skill/script code.
- **d169**: limit row shows % left, runout ("runs out in 28m") and reset time with timezone ("reset 13:55 CST"), no window label. With both the 5h and 7d windows, show the one that runs out first (a window with no runout before its reset ranks last; ties and no runout: the one with less % left).
- **d190**: drop the old "max N last month / N last week / N this week" stats now that the TREND one-liner exists.
- **d191**: drop the "next loop ..." autopilot info; keep the red stalled indicator.
- Done: HUD behaves as above with bats/unit coverage; once merged, run `ledger.sh decision enforce d169|d190|d191 <PR>` so `retire-enforced` retires them.
- Related open task: T20261124-363815 (d164, d166: cost display retired, runout coloring).

## Closed (2026-12-12)

- All three decisions were already on `main` before this run; no code change needed.
- d169: `rateSegs`/`firstToRunOut` in `hud/model.ts` (T20261124-363815, commit 3296f15); test `hud/pure.test.ts:952` (percent left, runs out in 28m, reset with timezone, no label).
- d190 and d191: commit 16a7315 (T20261127-294152); tests `hud/pure.test.ts:1573-1579` (no max / last month stats) and `:807-809` (red `stalled` stays, no next-loop text).
- `claude plugin test .`: 310 pass, 2 fail (the known T20261211-332871 failures).
- Not done here: `ledger.sh decision enforce d169|d190|d191 <PR>` (touches the owner's real ledger; run it with a merged PR number).

## Skills invoked

- TDD: no (docs-class close)
- Verification: yes (tests re-run on main)
- Diagnosing bugs: no
