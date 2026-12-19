---
status: Open
estimation: 2
depends_on: [T20261218-276338, T20261218-183581, T20261218-111757]
source: design T20261218-385153 (owner: "470, i like your suggestions", and "I like option B and the independent verifier from option C, and I want it only run during GREEN mode.", 2026-12-18)
description: Independent verifier subagent, GREEN usage mode only
---

# T20261218-660507: Independent verifier subagent, GREEN usage mode only

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S5.
- Option C: an independent verifier subagent for code, release and UNKNOWN deliveries (owner Q1), run only in GREEN usage mode and skipped in AMBER/RED where B's checks alone apply (owner Q3).
- Prompt for the verifier (read-only; re-runs one named test command in its own fresh clone and reports counts; never merges, never writes); model pick via `agent-pairing/scripts/pick-model.sh` (cheap model); takes a DOP slot (`dop-gate.sh`); not itself verified (no recursion); gate on `usage-mode.sh` GREEN.
- Records a first token sample of recent jobs (the cost was UNKNOWN in the design).
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- BATS: GREEN runs the verifier, AMBER and RED skip it and fall back to B; the verifier prompt states read-only; the DOP gate is consulted.

## Done criteria

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
