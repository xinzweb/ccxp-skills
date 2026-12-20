---
status: In Progress
estimation: 1
type: bug
source: owner, 2026-12-20 ("for hud, i saw WEEK runs out in 119.xh, then the MODE should be AMBER, but it's still GREEN"; "767 amber before reset")
related: T20261219-251657
description: usage MODE is AMBER whenever a window's projected run-out comes before its reset, with no marker rounding
claimed_by: cc1-9f320372:7e42391006972ee7
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-896827: usage MODE is AMBER whenever a window runs out before its reset

## Problem

- **Type**: bug
- Owner's words: "for hud, i saw WEEK runs out in 119.xh, then the MODE should be AMBER, but it's still GREEN." then "767 amber before reset".
- `agent-pairing/scripts/usage-mode.sh` makes a window AMBER only when the drawn marker cell is not the end (`round(p) < 10`, i.e. `p < 9.5`), so a run-out in the last 5% of the window stays GREEN.
  - Live example: WEEK used 29%, rate 0.6%/h, run-out in 119.9 h, reset in about 126 h, `p` 9.63, mode GREEN.
- New rule (owner's decision, supersedes d100000190's "GREEN only when the marker is at the end"):
  - AMBER whenever `runout_h` is not null and earlier than the time left to reset (equivalently `p < 10`, no rounding).
  - GREEN only when no window runs out before its reset.
  - RED keeps its current condition. The HUD may still draw the marker rounded.
- Update the spec comment of `usage-mode.sh`, `agent-pairing/model-picking.md`, README mentions, any HUD text stating the old rule, and the bats tests (`HUD_RATE_NOW` clock).
- Behaviour change = MINOR (d100000184): no version bump, tag or release.

## Decisions (guards)

- Warmup (no AMBER while the window is younger than `USAGE_MODE_WARMUP` = 900 s) stays: early-window burn rate is noisy and does not contradict the new rule (RED still applies).
- Hold (AMBER/RED returns to GREEN only after "no run-out before the reset" has held for `USAGE_MODE_HOLD` = 600 s) stays; it matters more now that the threshold is exact, so a run-out hovering at the reset does not flap.
- A tiny float tolerance (1e-6 cell) so a run-out exactly at the reset reads as "at the end" (GREEN).
