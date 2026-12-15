---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: T20261211-179014 survey of ipm/SKILL.md (epic E2)
description: ipm: script step 2's cron-mode eligibility filter
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-157032: ipm: script step 2's cron-mode eligibility filter

## Problem

- **Type**: chore
- Step 2's `CCXP_CRON_MODE=1` filter (Design with estimation, or Open with Retro source and estimation and no Category: quality) is a pure predicate over frontmatter. Script it (`ipm-eligible.sh <task-file>...`) and re-point `tests/ipm_cron_eligibility.bats`, which today greps the prose.
- Follow `skill-conventions` §9: script under `ipm/scripts/`, bats cases in `tests/ipm.bats`, SKILL.md step shortened to one call, behaviour identical.

## Done criteria

- The script lands with bats cases and the SKILL.md prose is replaced by a call (verify: `tests/ipm.bats`, `git diff` of `ipm/SKILL.md`).
