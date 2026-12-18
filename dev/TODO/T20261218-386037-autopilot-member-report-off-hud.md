---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-419896, T20261218-280305]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: off, final report, report and HUD across member clones
---

# T20261218-386037: `off`, final report, `report` and HUD across member clones

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- `_ap_off` (`:556-565`) prints a `clone <path>` line per member clone; `ap-done` (`:1434-1450`) scans each member clone's `dev/JOURNAL` since `started_at`, labelled `Merged <slug>:T<id>`.
- `report` prints one line per member (status, cycles today, reason) and `slot N: <slug>:T<id>`.
- The HUD AP cell shows a qualified `current_task` (`hud/scripts/hud-lib.sh:277-333`).
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `off` lists every member clone; `final-report` names a member's merged task before the clone is gone.
- `tests/autopilot_state.bats`: `report` shows a failed and an owned member.
- `tests/hud_lib.bats`: a qualified `current_task` renders in the AP cell without error.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
