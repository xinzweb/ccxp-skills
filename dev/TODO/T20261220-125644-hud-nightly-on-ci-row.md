---
status: In Progress
estimation: 1
source: owner request, this conversation, 2026-12-20
type: feature
claimed_by: cc1-50ac6891:280dfd6e16553da6
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261220-125644: HUD band: draw the nightly cell on the CI row

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner: "the nightly +++---+ should be at the same line as the CI on the HUD band"
- Today the band's CI cell is alone on the top row (`hud/model.ts` `ciRow`) and the nightly cell sits in the main row (`ORDER`, `itemFor` case `nightly`)
- Wanted: the nightly cell (text, colours, 7-day strip, narrow-width fallbacks) on the CI row, right after the CI cell
- `/hud details` layout stays as is unless it shares the code

## Second request: usage-mode cell at every width

- Owner: "I didn't see that in my band", about the usage-mode cell (`mode 🟢 G`, the GREEN/AMBER/RED mode colour)
- `hud/model.ts` `usageRow` appends the mode cell only when form <= 2, so a narrow (remote) terminal drops it
- Wanted: keep `mode 🟢 G` when it fits, fall back to the bare dot at forms 3+, never drop it while usage_mode data exists; test at a narrow width

## Design

- Owner, first request: "the nightly +++---+ should be at the same line as the CI on the HUD band". `ciRow` builds one row from the CI item plus the nightly item; the nightly shrinks first, then CI, then the nightly goes back to the main row (old behaviour) so it is never lost
- Owner, second request: "I didn't see that in my band", about the usage-mode cell (the GREEN/AMBER/RED mode colour, `mode 🟢 G`)
- Owner, refinement: "if at narrow, we only keep "mode", no need for DAY and WEEK". `usageRow`: with usage-mode data, the full row when it fits, else the mode cell alone (bare dot only if even that does not fit). `/hud details` unchanged
- Tests: `hud/pure.test.ts` (nightly on the CI row, narrow fallbacks; mode-only at narrow widths). Run with the repo's HUD test runner; bun/vitest were not installed on the job machine, so the band was checked by a node script instead
