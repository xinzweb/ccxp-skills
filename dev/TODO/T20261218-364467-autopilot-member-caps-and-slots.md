---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-280305]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: Per-member caps and slots, global caps shared
---

# T20261218-364467: Per-member caps and slots, global caps shared

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- New config keys `member_max_dop` (default 1) and `member_cycle_cap` (proposed 16 per day); state `members.<slug>.{cycles_today,busy}`; a slot entry gains `repo`.
- `next-visit` passes over a member at its cap (no spin); `ap-cap` (`:616`) and `ap-record` (`:800`) keep the global caps over all repos and count the member's cycle.
- `max_dop` and `reserved_slots` stay global (`autopilot/parallel.md:3-6`); `--urgent` walks tier 1 and 2 of members too.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: with `member_max_dop 1` a second pin of the same member is passed over while its first is busy, a pin of another member is returned.
- `tests/autopilot_state.bats`: `member_cycle_cap` reached skips the member until the day rolls; the global `cap` still prints `capped:cycles`.
- `tests/autopilot_state.bats`: `slots` shows the repo of a member slot; `config set` rejects out-of-range values.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
