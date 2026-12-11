---
status: Done
estimation: 2
blocked-by: T20261124-870400
source: owner request 2026-11-24 (decision d155), epic E2
related: [T20261124-870400]
description: Survey address-pr gate steps and drive phases for deterministic prose, move the highest-payoff part into a tested script, file the rest
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261124-444596: address-pr gates and drive phases: survey, then first script

## Problem

- **Type**: chore
- Epic E2. `address-pr/SKILL.md` 369 lines / 37747 B (hard gate 2a, review 2d, test plan 2e, notify 3 are long prose; `scripts/` already has 10 helpers); `drive/SKILL.md` 694 lines / 74633 B (Phase 3 Implement alone is 170 lines; only 4 scripts).
- Survey both with the method from the autopilot task: per step, deterministic versus judgment; list candidate scripts, expected lines removed and risks, ordered by payoff (lines removed and bugs found).
- Implement only the top candidate here (script plus bats tests, `SKILL.md` shortened to a call); file one task per further candidate under epic E2, `ccxp`, `retro`, `ipm`, `todo` skills included by the same ranking.
- Follow `skill-conventions`; behaviour identical; existing address-pr and drive bats stay green.

## Done criteria

- Survey table in this task's Closed section, one script landed with tests, follow-up tasks filed and linked in epic E2.

## Closed (2026-12-11)

Shipped in PR #PRNUM. Main already had `preflight.sh`, `wait-pr.sh`, `verify-close.sh`, `classify-change.sh`, `cross-repo-guard.sh`, `entry-gate.sh`, `merge.sh`, `review-threads.sh` and others; this run did only what was left.

Survey (deterministic versus judgment; ranked by payoff):

| Rank | Candidate | Where | Deterministic? | Lines removed (est.) | Risk | Outcome |
|---|---|---|---|---|---|---|
| 1 | `close-move.sh`: release Done, `git mv`, stage, epic-links sync | drive Phase 4 step 2, Phase 7 cross-repo block, Phase 7.0 order guard | yes (the order caused a real incident); the `## Closed` text stays judgment | ~15 | writes the task file | landed, `tests/drive_close_move.bats` (8 tests) |
| 2 | `claim-pr.sh`: claim branch, release-others, acquire, status-preserve | drive Phase 1, address-pr 1.6 `free`/`new`, ipm 3.4 | yes; Design versus In Progress is an argument | ~40 across 3 skills | writes task files, used live | T20261211-156876 |
| 3 | `pr-sync.sh` (1.5 status and PR ref) and approve trigger choice in `approve-dispatch.sh` | address-pr 1.5, 2.d | yes (fixed decision table) | ~25 | approval path, keep flags | T20261211-134169 |
| 4 | ipm: 8 bash fences, 0 scripts | ipm | not yet surveyed | unknown | unknown | T20261211-179014 |
| 5 | ccxp (17 fences) and retro (14 fences) | ccxp, retro | not yet surveyed | unknown | unknown | T20261211-274104 |
| - | address-pr 2.a hard gate, 2.d review judgment, 2.e test plan, drive Phase 2 design, 3.1 workflow, 6 blockers | | judgment, or already script-backed | 0 | | left as prose |
| - | todo (1 fence, 9 scripts) | | already script-backed | 0 | | skipped |

Tests run: `bats tests/drive_close_move.bats tests/drive.bats` (61 plus 8, all ok); the full `bats tests/` was not run (can hang on gh-go/bus/terms tests).

Follow-ups filed and linked in epic E2: T20261211-156876, T20261211-134169, T20261211-179014, T20261211-274104.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the script in one pass (docs-adjacent chore)
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs above plus verify-close.sh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, clean bill from the independent review
