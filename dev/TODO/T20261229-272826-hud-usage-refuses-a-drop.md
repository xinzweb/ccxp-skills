---
status: In Progress
estimation: 1
source: owner, conversation 2026-12-29
type: bug
description: HUD keeps a week percent the provider has set back, holds the mode at AMBER, and shows 0% for a window it does not know
claimed_by: cc1-9f320372:2a5e3d09501d45e0
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261229-272826: Fix stale HUD usage: a week set back within the same reset time is refused

## Problem

- **Type**: bug
- Owner: "i may have bug in the current hud usage, can you fix it?" and "current week is 4%". The HUD showed WEEK 74%.
- `hud/scripts/hud-rate-cache.sh`, `newer()`: within one reset time the higher percent always wins.
  - The weekly use was set back while `resets_at` stayed the same, so every true reading was refused and the mode stayed AMBER.
  - The history log takes the same value, and after such a drop `usage-mode.sh` computes a negative rate, cut to 0.
  - A day window the engine does not send is drawn as `0%`, as if it had been measured.
