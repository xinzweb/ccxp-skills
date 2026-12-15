---
status: Design
scheduled: 2026-12-07
estimation: 1
type: bug
source: CI on PR #429 (runs 49424975100 and 49425451892, 2026-12-15 00:00 and 00:03 UTC)
related: [T20261214-240060]
description: Three hud/pure.test.ts cases fail in the first five minutes after midnight because last_input_at falls on the previous day
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-106261: HUD tests fail just after midnight

## Problem

- `hud-ts` failed with 3 of 329 tests (`/hud details lacks the "lastat" cell` among them) on two runs started just after 00:00 UTC; the run at 23:51 UTC passed, and `claude plugin test .` on `main` passes at other times.
- `hud/pure.test.ts` takes `DETAIL_NOW` from the real clock and sets `last_input_at` to 300 seconds earlier; before 00:05 that is yesterday, so `formatStamp` (`hud/model.ts`) renders `you <Mon> <D> HH:MM` and the markers expecting `you HH:MM` miss.
- `NOW` at the top of the file has the same shape for a run that crosses midnight.

## Done

- The fixtures pin their clock (for example a fixed local noon), so the result does not depend on the time of day (d220: fix the cause, no retry, no skip).
- A case renders the previous-day form on purpose with a fixed `now`.
