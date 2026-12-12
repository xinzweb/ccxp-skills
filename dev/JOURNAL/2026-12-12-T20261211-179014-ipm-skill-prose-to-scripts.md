---
status: Done
scheduled: 2026-12-14
estimation: 2
source: T20261124-444596 survey (epic E2)
description: ipm: survey (8 bash fences, 0 scripts) and first script
claimed_by:
claimed_role:
---

# T20261211-179014: ipm: survey (8 bash fences, 0 scripts) and first script

## Problem

- **Type**: chore
- Survey rank 4 (T20261124-444596). `ipm/SKILL.md` is 312 lines with 8 bash fences and no `scripts/` directory. Survey its steps (deterministic versus judgment), land the top candidate with tests, file the rest.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).

## Survey

- Deterministic: step 0 Monday date; step 1 and 1.5 carry-over and seeded-candidate read (landed); step 2 cron eligibility filter; step 5 cut-advance, skeleton render and `scheduled:` stamping.
- Judgment (stays prose): step 0.1 sweep park calls, step 2 candidate fold-in, step 3 design pass, step 4 commit-or-cut, step 5b ROADMAP edits, step 6 Slack text.
- Already scripts elsewhere: `_ipm/current.sh`, `_ipm/ipm-iteration-drain-check.sh`, `_ipm/stamp-scheduled.sh`.

## Closed (2026-12-12)

- Shipped: `ipm/scripts/ipm-carry.sh` (steps 1 and 1.5 as one read-only call), 8 bats cases in `tests/ipm.bats`, `ipm/SKILL.md` steps 1 and 1.5 merged into one call (312 to 294 lines), `ipm no-scripts` removed from the coverage baseline. PR: this one.
- Design PR skipped: the task text states the scope.
- Follow-ups filed and staged (next iteration, end of queue): T20261212-277861 (cut-advance), T20261212-157032 (cron eligibility filter), T20261212-181194 (ipm-weekly skeleton and stamping).
- Checked: `bats tests/ipm.bats tests/ipm_current.bats tests/ipm_cron_eligibility.bats tests/skill_script_contract.bats` green; `skill_score.py --coverage --coverage-check` and `--check` green.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the script (behaviour-preserving extraction)
- Verification (`ccxp-skills:verification-before-completion`): yes, test and score gates run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
