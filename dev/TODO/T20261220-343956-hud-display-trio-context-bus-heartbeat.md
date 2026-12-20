---
status: In Progress
estimation: 1
source: owner request, this conversation, 2026-12-20 ("go all")
description: HUD display trio: CONTEXT row aligned, BUS label with quoted names, heartbeat glyph with coloured age
claimed_by: cc1-50ac6891:6dae3e232fdc0329
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261220-343956: HUD display trio: CONTEXT row, BUS label, heartbeat

## Problem

- **Type**: feature
- Owner-requested, display-only HUD changes (MINOR; all information shown today stays, removing UI information is MAJOR).
- (1) Details SESSION row becomes `CONTEXT <bar> NN% |`, its `|` aligned to the second `|` of the DAY/WEEK rows.
- (2) Bus label `bus` becomes `BUS`, profile names quoted: `"home"`, `"work"`.
- (3) The bus "now" text becomes `♥` (pid alive, `bus_pid_live`) or `✗` (gone), then the last-activity age coloured fresh/quiet/stale, e.g. `BUS "work" ♥ 3m · "home" ♥ now`.
- No per-second pings: liveness comes from the existing cached helper data.
- Update bats and golden tests (`hud/pure.test.ts`, `tests/hud_bus.bats`) and `hud/README.md`.
