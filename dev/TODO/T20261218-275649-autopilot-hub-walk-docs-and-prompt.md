---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-280305, T20261218-364467, T20261218-218958, T20261218-386037]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: Docs, dispatcher prose and dispatch prompt for the hub walk
---

# T20261218-275649: Docs, dispatcher prose and dispatch prompt for the hub walk

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: chore
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- `autopilot/SKILL.md:27-30, 62, 92, 143`, `autopilot/parallel.md:7, 12-21, 49`, `autopilot/binding.md:11-17`, `task/hub.md:13`: the hub-started walk, member sync before `next-visit`, `clone-of` before `task-ready.sh`, member clones at `off`.
- `ap-dispatch-prompt` (`autopilot-state.sh:1394-1410`) names the member slug in the authorization line; `autopilot/dispatch-prompt.md` unchanged otherwise.
- Note the MINOR classification and that no `/migrate` unit is needed; the version bump itself is a separate maintainer step.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `dispatch-prompt` for a member cycle names the member slug and not "this repo only".
- `tests/skill_script_contract.bats` and `tests/single_skill_rules.bats` pass after the SKILL.md edit.
- `tests/autopilot_state.bats`: a doc grep test that `parallel.md` mentions `clone-of` and `member-sync`.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
