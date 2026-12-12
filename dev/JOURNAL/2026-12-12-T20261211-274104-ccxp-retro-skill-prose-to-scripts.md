---
status: Done
scheduled: 2026-12-07
estimation: 2
source: T20261124-444596 survey (epic E2)
description: ccxp and retro: survey (17 and 14 bash fences) and first script
claimed_by:
claimed_role:
---

# T20261211-274104: ccxp and retro: survey (17 and 14 bash fences) and first script

## Problem

- **Type**: chore
- Survey rank 5 (T20261124-444596). `ccxp/SKILL.md` is 649 lines (17 bash fences, 8 scripts), `retro/SKILL.md` 637 lines (14 fences, 7 scripts). Survey with the same method, land the top candidate with tests, file the rest. `todo/SKILL.md` (222 lines, 1 fence, 9 scripts) is already script-backed: skip.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).

## Closed (2026-12-12)

- Shipped in the PR carrying `retro/scripts/journal-sweep.sh` and `tests/retro_journal_sweep.bats` (Phase 2b's move half: Done-status find, closed-date parse, `git mv`, epic-link sync, scoped doc-lint); `retro/SKILL.md` 637 to 625 lines, behaviour identical (the branch is now created only when something moves).
- Survey, same method as the ipm survey (PR #309). `ccxp/SKILL.md` is already mostly script-backed (8 scripts; remaining fences are calls, env decisions or judgment: standup judgment JSON, Slack read-back, `taskid-slacklink`). `retro/SKILL.md` keeps judgment in Phases 2, 4, 5 (grading, action items, report prose).

| Step | Class | Disposition |
|---|---|---|
| retro Phase 2b journal-move sweep | deterministic | landed (this task) |
| ccxp 1.3b changed-markdown lint | deterministic, duplicated in `reclaim-sweep-pr.sh` | T20261212-247805 |
| retro Phase 1c stale escalation rules A/B | deterministic | T20261212-366577 |
| retro Phase 1 step 11 cron utilization loop | deterministic | T20261212-392574 |
| ccxp 1.4a read-back, Phase 6 send and webhook fallback | mixed (Slack tools) | stay prose |
| retro Phases 2, 4, 4c-4g, 5 | judgment | stay prose |

- Follow-ups filed: T20261212-247805, T20261212-366577, T20261212-392574 (staged in the queue and epic E2).
- Verified: `bats tests/retro_journal_sweep.bats tests/retro_window_metrics.bats tests/lessons.bats tests/drive.bats` green; `skill_score.py --coverage-check` no new gaps; `lint-docs.sh retro/SKILL.md` clean.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no (tests written alongside, not a separate red-first run)
- Verification (`ccxp-skills:verification-before-completion`): yes, local test and lint runs above
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: see PR
