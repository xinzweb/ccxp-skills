---
status: Design
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d251), relayed by bus note, 2026-12-15
related: T20261214-821921
type: feature
description: HUD - DAY window at 1 cell per hour, WEEK window at 1 cell per day
claimed_by: cc1-9f320372:7ad452a1589b4f8e
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261215-202390: HUD DAY and WEEK cell density

## Problem

- **Type**: feature
- Relayed through the work session (owner's request in the work profile, d251). Owner, verbatim: "for ccxp hud, another question, can we reduce the number of cells for DAY and WEEK? for DAY, I just want 1 cell per hour, and for WEEK i want 1 cell per day."
- Pointer: `hud/scripts/hud-rate-cache.sh` logs the day window at `_HRC_SLOT_SEC=900` (15 minutes) and the week window at `_HRC_WEEK_SLOT_SEC=3600` (1 hour), added by `T20261214-821921`.
- Ask: render DAY at 1 cell per hour and WEEK at 1 cell per day. Aggregate the finer samples per bucket (last or max per bucket: the designer's call); whether to sample at the coarser step too is also the designer's call.
- Done looks like: the DAY strip shows 24 hourly cells and the WEEK strip 7 daily cells in the band and in `/hud details`, from the existing log without losing history.
- Needs: README update and tests (`tests/` bats for the cache, the HUD model tests for the strips).
