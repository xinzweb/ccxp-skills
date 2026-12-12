---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: T20261124-444596 survey (epic E2)
description: ipm: survey (8 bash fences, 0 scripts) and first script
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-179014: ipm: survey (8 bash fences, 0 scripts) and first script

## Problem

- **Type**: chore
- Survey rank 4 (T20261124-444596). `ipm/SKILL.md` is 312 lines with 8 bash fences and no `scripts/` directory. Survey its steps (deterministic versus judgment), land the top candidate with tests, file the rest.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).
