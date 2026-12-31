---
status: Parked
estimation: 1
depends_on: [T20261218-272044]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: hub-pins.sh --all: every member's pins in pin order
---

# T20261218-198333: `hub-pins.sh --all`: every member's pins in pin order

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- Add `hub-pins.sh --all <hub-clone>` printing `<member-slug><TAB><task-id>` per pin in pin order, for every pin that names a `## Members` entry (full slug or a short name matching exactly one member); ambiguous short names and non-members are skipped (`task/scripts/hub-pins.sh:43-59` is the per-member filter to extend).
- It prints the plain slug for H too; mapping H's own slug to a bare id is the caller's job (T20261218-280305).
- The per-member mode and its fail-open rule (no output, exit 0) stay unchanged.
- This is the first segment of the hub walk list (the pins, in pin order) that the hub-started run resolves for all members at once.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/todo_hub.bats`: `--all` prints slug and id in pin order for two members.
- `tests/todo_hub.bats`: a short name shared by two members is skipped, a pin naming a non-member is skipped.
- `tests/todo_hub.bats`: a hub with no origin ref or no HUB.md prints nothing and exits 0; the per-member mode output is byte-identical to before.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
