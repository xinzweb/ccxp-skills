---
status: Parked
estimation: 1
depends_on: [T20261218-272044, T20261218-280305]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: Slots carry the member repo; the existing global caps count member cycles
---

# T20261218-364467: Slots carry the member repo; the existing global caps count member cycles

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor") (section "Caps, slots, failures"). Re-scoped 2026-12-19: this was "per-member caps and slots"; the owner's model has no member config, so `member_max_dop`, `member_cycle_cap` and the `members.<slug>` counters are dropped. The task stays (not removed) for the part that remains: a member cycle in a slot and in the ledger.
- A slot entry gains an optional `repo` (`{task, since, urgent?, repo?}`, `autopilot/scripts/autopilot-state.sh:585`; `autopilot/parallel.md:41`); `busy on <slug>:T<id>` fills it; the ledger row of a member cycle carries the repo short name (`parallel.md:35`).
- `ap-cap` (`:619-630`) and `ap-record` (`:803-833`) already count cycles by number, so `daily_cycle_cap` and `daily_merge_cap` cover every repo with no change; this task adds the test that proves it.
- `max_dop` and `reserved_slots` stay global (`parallel.md:3-6`); `--urgent` walks tier 1 and 2 of members too (`parallel.md:6`).
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `slots` shows the repo of a member slot; a bare id has no `repo`.
- `tests/autopilot_state.bats`: with `daily_cycle_cap 1`, one member cycle makes `cap` print `capped:cycles` for a hub task too.
- `tests/autopilot_state.bats`: `busy on <slug>:T<id> --slot 2` and a bare id in slot 1 run side by side under `max_dop`; `routine-free` counts both.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
