---
status: Done
estimation: 2
blocks: [T20261124-158321]
source: owner request 2026-11-24 (decision d158), epic E3
description: Drive Phase 6 and autopilot pick work the first open leaf of the dependency chain; the goal stays In Progress, no skipping
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261124-112157: Drive and autopilot work the first open leaf

## Problem

- **Type**: feature
- Epic E3 (`dev/EPICS/E3-dependency-chain.md`); owner's words: "I want to remove 'blocked', and replace by its dependency chain."
- Do: `/drive` Phase 6 records `depends_on` instead of writing `Blocked by` and keeps the goal's real status (drops the `status.sh Blocked` mirror); auto-pick and `/autopilot` work the first open leaf from `todo-deps.sh chain`; autopilot `bottom` and `park` guards read `depends_on`; `todo-gated` drops `Blocked by` and reads `needs:` (auto-pick and the ccxp pre-flight gate, epic spec item 5). Resolves epic open question Q4.
- SKILL.md edits minimal and net-zero (autopilot/SKILL.md is size-sensitive for skill quality); detail goes to docs and scripts. Tests: `tests/todo-next.bats`, `tests/autopilot_state.bats`, drive eval where one exists.

## Closed (2026-12-11)

- Shipped in the PR for branch `t20261124-112157-first-open-leaf` (see git log); sub-task (d) of epic E3.
- `todo/scripts/_lib.sh`: `todo-needs` reads `needs:`; `todo-gated <status> [file]` gates on a non-empty `needs:` or a typed/prose `Blocked by` wait, no longer on `Blocked by T<id>` (a dependency now).
- `todo/scripts/todo-deps.sh leaf T<id> [--exclude ..]`: first free open leaf (not excluded, Done/Parked, gated, event or peer-claimed); none free exits 1, nothing written.
- `todo-next.sh --skip-gated` and `autopilot-state.sh top` replace a dependant by its leaf (deduplicated, held and in-flight ids excluded); `eligible` reads `needs:`.
- `/drive` Phase 6 records `depends_on` and keeps the real status; the `status.sh Blocked` mirror is dropped (Q6). Q4 answered: a goal whose leaves are all unavailable is passed over, the cycle takes the next queue task.
- Autopilot `bottom`/`park` guards no longer exist (retired in T20261124-115593), so there was nothing to change there.
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe counts the new bats tests and the leaf logic in the already-large autopilot-state.sh and todo-deps.sh; the logic is small and tested, splitting those files is outside this task.
- Not done here: the ccxp pre-flight gate (`dev/daily-ccxp.sh`) lives in consumer repos.
- Tests: `tests/autopilot_state.bats`, `todo-next.bats`, `todo-lib.bats`, `todo-deps.bats` plus related suites pass.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: see PR
