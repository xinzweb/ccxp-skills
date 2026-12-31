---
status: Parked
estimation: 1
depends_on: [T20261218-272044, T20261218-280305]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: next-visit walks each member's queue.md tiers in ## Members order, one cursor per (member, tier)
---

# T20261218-218958: `next-visit` walks each member's `queue.md` in `## Members` order, one cursor per (member, tier)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- With `hub_walk` on, after the pins segment (T20261218-280305), walk each member's `queue.md` in `## Members` order, tiers 1 to 4 inside a member, each tier in queue order from its cursor (`_ap_rotate` `autopilot/scripts/autopilot-state.sh:899`) exactly like the local loop (`:1067-1070`). H's own queue sits at its `## Members` position when listed, else last, with bare ids and the cursor keys `1` to `4`.
- Cursor key per (member, tier): `hub#<slug>:<tier>` (T20261218-423806); the carry over `off`/`start` is the existing one (`:416`).
- `--urgent` walks tier 1 and 2 of every member, in walk order (member-major).
- The per-repo prune already exists (T20261218-280305); this stage only adds the tier lists. `lap-end` (`:1114-1135`) and `pickable` stay correct with qualified visited ids; a lap with no progress still ends `idle`.
- No new config: `hub_walk` is the only switch.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: member-major order across H and two members (pins, then each member's tiers 1 to 4), with the per-(member, tier) cursors advancing independently.
- `tests/autopilot_state.bats`: a wake after a visit resumes at the first unvisited item of the walk; the next lap leads each segment with the task after its cursor.
- `tests/autopilot_state.bats`: a lap over three repos ends with `lap-end` printing `continue` or `idle` as today; a not-ready member does not stop the lap from ending.
- `tests/autopilot_state.bats`: `--urgent` returns only tier 1 and 2 tasks of every member.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
