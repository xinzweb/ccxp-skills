---
status: In Progress
scheduled: 2026-12-07
estimation: 2
source: T20261124-444596 survey (epic E2)
description: ccxp and retro: survey (17 and 14 bash fences) and first script
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-274104: ccxp and retro: survey (17 and 14 bash fences) and first script

## Problem

- **Type**: chore
- Survey rank 5 (T20261124-444596). `ccxp/SKILL.md` is 649 lines (17 bash fences, 8 scripts), `retro/SKILL.md` 637 lines (14 fences, 7 scripts). Survey with the same method, land the top candidate with tests, file the rest. `todo/SKILL.md` (222 lines, 1 fence, 9 scripts) is already script-backed: skip.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).
