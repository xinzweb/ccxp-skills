---
status: Design
scheduled: 2026-12-14
estimation: 3
source: T20261211-179014 survey of ipm/SKILL.md (epic E2)
description: ipm: script step 5's ipm-weekly.md skeleton and scheduled stamping
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-181194: ipm: script step 5's ipm-weekly.md skeleton and scheduled stamping

## Problem

- **Type**: chore
- Given the committed ids and cuts (judgment, passed in), render the `ipm-weekly.md` tables with `taskid-mdlink`, drop the `Pre-IPM staging` marker of an existing stub, and set `scheduled: ${SCHEDULED}` (always overwrite) on each committed task file; also step 0's Monday computation. Step 5b's ROADMAP archive rule (4-week roll-off) is a later, separate candidate.
- Follow `skill-conventions` §9: script under `ipm/scripts/`, bats cases in `tests/ipm.bats`, SKILL.md step shortened to one call, behaviour identical.

## Done criteria

- The script lands with bats cases and the SKILL.md prose is replaced by a call (verify: `tests/ipm.bats`, `git diff` of `ipm/SKILL.md`).
