---
status: In Progress
estimation: 1
source: Owner chat 2026-12-11
type: bug
description: HUD reset time shows a weekday (reset Thu 19:00 CST); show the ISO date instead
claimed_by: cc1-9f320372:17ade4a61893035e
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-289628: HUD reset time shows the date, not the weekday

## Problem

- **Type**: bug
- Owner: "bug in ccxp hud, where we show "work day" like "reset Thu 19:00 CST", but I want to see the date, e.g. "reset 2026-12-17 19:00 CST""
- `hud/model.ts` `formatResetClock` prefixes the weekday (`Thu`) when the reset is not today; used for both the five-hour and seven-day windows.
- Done: a reset on another day reads `reset YYYY-MM-DD HH:MM <TZ>`; README and tests match.
