---
status: In Progress
estimation: 1
source: owner chat 2026-12-17
type: chore
description: HUD DAY/WEEK bar pace tick becomes `$` instead of the heavy vertical
claimed_by: cc1-9f320372:3e90538ec06555de
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261217-382291: HUD pace tick is `$`

## Problem

- **Type**: chore
- The DAY and WEEK 10-cell %left bars draw the even-pace tick as `┃` (`hud/model.ts:643`, legend `hud/legend.ts:65-67`).
- The owner runs the HUD in mono color, asked whether the "double vertical line" is needed, and rejected thin lines (`│ | ▏ ╎ ¦`) and fill patterns (`▓ ▒ ▌`, a gap).
- Owner: "I like $ all the time, thoughts?"
- Done: every place the tick is drawn or documented shows `$`; the bar stays exactly 10 columns; nothing else about the bar changes.

## Design

- **Decision (owner, 2026-12-17, chat)**: the pace tick is `$`, always, everywhere the bar is drawn. Fixed glyph, no config option.
- Reasons:
  - ASCII, and always one column wide (diamonds are East-Asian ambiguous width).
  - `$` is used nowhere else in the HUD (the API cost cell was retired, d166/d167).
  - Unlike `│` (band cell separator) and `|` (details group separator), it cannot be confused with a separator.
- Scope: `hud/model.ts`, `hud/legend.ts`, `hud/HELP.md`, `hud/README.md`, tests (`hud/pure.test.ts`, `hud/hooks.test.tsx`); no shell renderer under `hud/scripts` draws the bar (grep finds no tick there).
