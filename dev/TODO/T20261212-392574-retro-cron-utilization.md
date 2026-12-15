---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: retro: script Phase 1 step 11's cron-utilization log loop
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-392574: retro: script Phase 1 step 11's cron-utilization log loop

## Problem

- **Type**: chore
- Phase 1 step 11 is a log-grep loop (active minutes, max cost, tool calls, stop reason, preflight ratio per `ccxp-*.log`). Script it as `retro/scripts/cron-utilization.sh <log-dir> [--since]` with fixture logs in bats.
- Follow `skill-conventions` §9: script under `retro/scripts/`, bats cases in `tests/`, SKILL.md step shortened to one call, behaviour identical.

## Done criteria

- The script lands with bats cases and the SKILL.md prose is replaced by a call (verify: the new `tests/` file, `git diff` of `retro/SKILL.md`).
