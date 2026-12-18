---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-364467]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: Tier walk of unpinned member tasks (hub_walk=all) 
---

# T20261218-218958: Tier walk of unpinned member tasks (`hub_walk=all`)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- With `hub_walk=all`, after the pins, walk tier by tier (1 to 4); inside a tier H first, then the members in `## Members` order, each rotated by its own cursor (`_ap_rotate` `:896`).
- The per-repo prune already exists (T20261218-280305); this stage only adds the tier lists.
- `lap-end` (`:1111-1133`) and `pickable` stay correct with qualified visited ids.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: tier-major order across H and two members, with per-repo cursors advancing independently.
- `tests/autopilot_state.bats`: a lap over three repos ends with `lap-end` printing `continue` or `idle` as today.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
