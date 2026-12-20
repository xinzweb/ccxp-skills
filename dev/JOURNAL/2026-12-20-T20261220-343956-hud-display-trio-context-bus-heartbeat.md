---
status: Done
estimation: 1
source: owner request, this conversation, 2026-12-20 ("go all")
description: HUD display trio: CONTEXT row aligned, BUS label with quoted names, heartbeat glyph with coloured age
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-20)

- Shipped in PR #804, "feat(hud): CONTEXT row aligned, BUS label with quoted names, heartbeat glyph (T20261220-343956)"; a second commit fixed two low review findings (doc comment, keep peers when the alive step fails).
- Details SESSION: `CONTEXT <bar> NN% │`, padded so its `│` sits under the DAY/WEEK `│` after the percent. The bar and number stay context LEFT (the word `left` is gone from the row, per the requested form; HELP and README say so).
- Bus: label `BUS`, every profile name quoted. Details others are `"name" ♥|✗ age`:
  - liveness is `others[].alive` from `_bus/bus.sh info --json` (`bus_entry_alive`, which uses `bus_pid_live`), carried through the cached `hud-bus.sh` info, so no per-second ping.
  - age colour: fresh under 15 minutes (green), quiet under 6 hours (default), stale after (amber); `✗` is the error tone.
- Display-only, MINOR; nothing shown before is removed except the word `left`. No version bump, tag or release (10.1.0 is cut separately).
- Tests: `hud/pure.test.ts`, `hud/hooks.test.tsx`, `tests/bus.bats`, `tests/hud_bus.bats`; docs: `hud/README.md`, `hud/HELP.md`, `hud/legend.ts`.
