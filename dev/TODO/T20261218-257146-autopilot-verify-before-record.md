---
status: Open
estimation: 2
depends_on: [T20261218-276338, T20261218-183581]
source: design T20261218-385153 (owner: "470, i like your suggestions", and "I like option B and the independent verifier from option C, and I want it only run during GREEN mode.", 2026-12-18)
description: Autopilot verifies each cycle before record
---

# T20261218-257146: Autopilot verifies each cycle before `record`

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S4.
- In `autopilot/SKILL.md` (record step, `:113-115`) and the state script: a `MERGED:`/`ADVANCED:` line counts only when `verify-delivery.sh` passes; a failed check records `stalled` with the reason, never `merged` (owner Q4: from the first stage).
- Keeps `merged_count` and the daily cap honest (`ap-cap`, `ap-record` in `autopilot/scripts/autopilot-state.sh`).
- No claim PR left open after a cycle is part of the check.
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/` BATS for the state script: a verified `MERGED:` records `merged`; a failing verification records `stalled`; an unverifiable line is not upgraded.

## Done criteria

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
