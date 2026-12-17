---
status: In Progress
estimation: 1
source: owner request in conversation, 2026-12-16 (after running /hud help); follows PR #613 (T20261216-906176, the retro look)
related: T20261216-906176
type: feature
description: HUD NO_COLOR drops colour only (no fallback machinery) and a new /hud help legend topic
claimed_by: cc1-9f320372:66321e3b78e4ac14
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-143335: HUD: NO_COLOR drops colour only, and add /hud help legend

## Problem

- **Type**: feature
- Owner's words after running `/hud help`: "well, let's also patch up the hud. I am not sure why we support both colored an uncolored? also, it will be good to have a quick legend for the emojis we used."
- Asked what to do with NO_COLOR, the owner answered "Drop colour only (Recommended)": keep honouring NO_COLOR (it is a standard), but delete the extra fallback machinery (the dividers coming back, the plain fill glyphs, the uppercased alert markers). Under NO_COLOR the screen just loses colour.
- Today (after PR #613) NO_COLOR and a terminal under 40 columns (or an unknown width) still draw the OLD fallbacks: gray fill, reverse-video failure, the two dividers, shouted markers, block fill glyphs.

### What "done" looks like

- **NO_COLOR = colour removed only**
  - Same rows and text as the retro look, minus the colours (no foreground colour, no background, no inverse anywhere); bold, underline and the check and cross marks stay, so a failure reads as bold + underline + cross.
  - Removed: the `plain` fill-text swap (`plainSegs`), the marker uppercasing in `alertSegs`, the dividers, the gray fill, the reverse video.
  - Under 40 columns or with an unknown width: the same retro look, no dividers (if impossible, one line of reasoning in the PR).
  - Code and tests that only served those paths are deleted.
- **`/hud help legend`**
  - New help topic, listed in the topics list, showing every glyph the HUD draws, grouped by row (WORK, QUEUE, AUTOPILOT, bus, usage, CI and nightly, the retro failure style), one line per glyph: glyph, meaning, example.
  - Built from one table in code if practical, with a test that every glyph literal used in `hud/model.ts` appears in the legend, so it cannot drift.
  - No extra row in `/hud details`; at most a dim pointer to `/hud help legend` in the existing help text.
- **Docs**: `hud/README.md` and `hud/HELP.md` updated (the NO_COLOR text, the colors topic, the legend topic).
