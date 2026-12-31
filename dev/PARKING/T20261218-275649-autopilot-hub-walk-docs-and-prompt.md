---
status: Parked
estimation: 1
depends_on: [T20261218-272044, T20261218-280305, T20261218-364467, T20261218-218958, T20261218-386037]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: Docs, dispatcher prose and dispatch prompt for the hub walk
---

# T20261218-275649: Docs, dispatcher prose and dispatch prompt for the hub walk

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: chore
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- `autopilot/SKILL.md:27-30, 62, 92, 143`, `autopilot/parallel.md:6, 13-22, 41`, `autopilot/binding.md:11-17`, `task/hub.md:13`: the `hub_walk` key (default off), the walk list (pins, then each member's `queue.md` in `## Members` order), the one cursor set (`hub#<slug>:<tier>` in `cursors`), member sync before `next-visit`, `clone-of` before `task-ready.sh`, a not-ready member skipped for the lap, member clones at `off`. Document the key only now that the pins and the member segments have both landed.
- Say that no new member config exists and that the existing caps, `max_dop`, `reserved_slots`, `idle_retry_minutes` and `probe_recheck_hours` apply unchanged.
- `ap-dispatch-prompt` (`autopilot-state.sh:1459-1475`) names the member slug in the authorization line; `autopilot/dispatch-prompt.md` unchanged otherwise.
- Note the MINOR classification and that no `/migrate` unit is needed; the version bump itself is a separate maintainer step.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `dispatch-prompt` for a member cycle names the member slug and not "this repo only".
- `tests/skill_script_contract.bats` and `tests/single_skill_rules.bats` pass after the SKILL.md edit.
- `tests/autopilot_state.bats`: a doc grep test that `parallel.md` mentions `clone-of`, `member-sync` and `hub_walk`, and no doc mentions `member_cycle_cap`.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
