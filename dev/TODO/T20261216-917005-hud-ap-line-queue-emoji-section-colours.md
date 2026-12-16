---
status: In Progress
estimation: 1
source: owner conversation 2026-12-16 (job 1254; "507 go")
description: HUD AUTOPILOT trend on the stats row, emoji QUEUE row, section colours instead of the two divider rows
claimed_by: cc1-9f320372:2da5c53f573113c8
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-917005: HUD AUTOPILOT line, QUEUE emoji, section colours

## Problem

- **Type**: feature
- Owner's words, in order:
  - "Also the hud AUTOPILOT trend can be in the same row as its stats, right?"
  - "HUD, for QUEUE row, anyway we can do similar emoji tricks to make it shorter?"
  - "Also, can we color code the HUD sections, so that we can remove the "---" two separators? this will save us another 2 rows."
  - "507 go" (approved: three HUD changes in `hud/model.ts`, one task, after 1251 and 1253, release once at the end)
- AUTOPILOT line (`apStatsVariants`, AUTOPILOT section in `hud/model.ts`):
  - Today: `24h: 8 merged ▲ / 26 loops · average 5.2/day · working…, claimed… · AP 32 ▂▃▅▆▇▅* merged/wk`; the trend wraps onto its own row.
  - New: `✅ 8/24h ▲ 🔁26 AVG = 5.2/day | AP 32 ▂▃▅▆▇▅* /wk` (about 50 columns).
  - Keep `working N, claimed M` when shown (dim cell before the trend); keep the ▲/▼, no-arrow and `~` estimate rules.
  - One-row band 24h cell: `✅8▲/🔁26 AVG 5.2/d`, then `✅8▲`.
- QUEUE (`queueVariants`):
  - Today: `queue (main) 44 = 30 ready | 6 waiting on deps | 3 epics | 2 claimed | 1 need a human · Queue 172 ▇▇▆▆▅▅* -9`.
  - Details: `📋 44 @main = 🟢30 🔗6 📚3 🔒2 🙋1 | 172 ▇▇▆▆▅▅* -9`; band: `📋44 🟢30 🔗6 📚3`, then `📋30/44`.
  - Glyphs: 📋 total, 🟢 ready (stays green), 🔗 waiting on deps, 📚 epics, 🔒 claimed by another session, 🙋 needs a human; zero parts stay dim; working-tree fallback shown as `@wt`.
- Section colours replace the `──── session ────` and `──── repo ────` rows:
  - Tint the left label column per group: top (CI, RCA, SUPPORT), session (SESSION, WORK, RELEASE, LEDGER), repo (CLONE, HUB, QUEUE, AUTOPILOT).
  - Theme colours only (e.g. blue, magenta, one more); never a status colour (green, yellow, red), never cyan (bus names).
  - Colour off (NO_COLOR, or a theme/renderer without colour): draw the dividers as today.
- Width and docs:
  - All new glyphs are Emoji_Presentation (2 columns); use `displayWidth` / `charWidth` (`hud/fill.ts`); tests per form at its boundary width plus a row-never-exceeds-width test.
  - Update `hud/README.md` and `hud/HELP.md` (examples, glyph legend, layout table); update the superset test if it pins the dividers.
  - Release notes line goes in the PR; no release under this task.
- Done: the three changes merged via `/address-pr`, tests green in `hud/pure.test.ts`.
