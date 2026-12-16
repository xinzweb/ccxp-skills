---
status: Done
estimation: 1
source: owner conversation 2026-12-16 (job 1254; "507 go")
description: HUD AUTOPILOT trend on the stats row, emoji QUEUE row, section colours instead of the two divider rows
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-16)

- Shipped in the PR that carries this file (hud/model.ts, hud/fill.ts, hud/render.tsx, hud/README.md, hud/HELP.md, hud/pure.test.ts, hud/hooks.test.tsx).
- Met:
  - AUTOPILOT progress `✅ 8/24h ▲ 🔁26 AVG = 5.2/day | AP 32 ▂▃▅▆▇▅* /wk` (49 columns): the trend stays on the stats row from 61 terminal columns (test "AP progress (details)").
  - QUEUE `📋 44 @main = 🟢30 🔗6 📚3 🔒2 🙋1 | 172 ▇▇▆▆▅▅* -9`, band `📋44 🟢30 🔗6 📚3`, then `📋30/44` (tests "QUEUE: ...").
  - Section colours replace the two dividers; NO_COLOR draws them again (tests "details colours" and the two hooks tests).
- Found on the way: `🟢` (U+1F7E2) was counted one column wide by `hud/fill.ts`; the range U+1F7E0 to U+1F7EB is now wide (test "glyphs").
- Not done here: no release (a separate release job follows); release-notes line is in the PR.
- Quality probe: shellcheck clean; the other scanners were not installed (skipped).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; new tests in hud/pure.test.ts and hud/hooks.test.tsx
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one test-helper detour (a local `detailRows` wrapper dropped the new argument)
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr
