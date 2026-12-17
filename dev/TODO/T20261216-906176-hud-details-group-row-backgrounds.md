---
status: Design
estimation: 1
source: this conversation, 2026-12-16 (owner feedback after updating to 8.2.0)
related: T20261216-917005
type: feature
description: /hud details tints the rows of each group with a background (config sectionFill), not the label foreground
claimed_by: cc1-9f320372:c1e6ffdc261bae16
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-906176: /hud details: a background colour per group, not a label tint

## Problem

- **Type**: feature
- Owner, after updating to 8.2.0: "hud, nice try on the color, but I don't want the color to change the front color to disinguish 3 session, but to change the background color of those rows, can you do it? (that will also change the hud's config on background color)"
- 8.2.0 (T20261216-917005, PR #609) tints the label column per group (foreground): blue for CI/RCA/SUPPORT, magenta for SESSION/WORK/RELEASE/LEDGER, gray for CLONE/HUB/QUEUE/AUTOPILOT; under NO_COLOR the two dividers come back
- Wanted:
  - no foreground tint; labels go back to their previous look
  - every row of a group (top: CI, RCA, SUPPORT; session: SESSION, WORK, RELEASE, LEDGER; repo: CLONE, HUB, QUEUE, AUTOPILOT), across the full width as the fill bar is drawn today, gets that group's background (`fillStyleFor` per row group, `hud/render.tsx`, `hud/fill.ts`)
  - config key `sectionFill: { top, session, repo }`, each value like `fillColor` (named colour with theme tints, or `#rrggbb`); defaults blue / purple / gray; `fillColor` stays the one-row band fill and the fallback for an unset group; `sectionFill: false` turns it off
  - `/hud config` shows and writes the key next to `fillColor`
  - NO_COLOR, unknown width, under 40 columns, or `sectionFill: false`: no per-group background and the two dividers come back; red alert rows keep winning
- Done: tests in `hud/pure.test.ts`, `hud/configure.test.ts`, `hud/hooks.test.tsx`; `hud/README.md` (config table, Fill, details layout) and `hud/HELP.md` updated; the owner's config file is not edited
