---
status: Done
estimation: 1
type: feature
depends_on: [T20261212-547054, T20261212-734106, T20261212-165210]
source: design T20261212-346021 (PR #334), sub-task 5
related: T20261212-346021
description: task router 5/7: migrate call sites to /task <verb>
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-122198: task router 5/7: migrate call sites to /task <verb>

## Problem

- **Type**: feature
- Parent: [T20261212-346021](T20261212-346021-task-router-skill-consolidation.md), section "Proposed sub-tasks", item 5 (design merged in PR #334; read its sections 2 to 5 first).
- Scope: docs, skill bodies, scripts' strings and bats assertions, `routines.default.yml` (the `/todo list` lines there are commented out), evals; one PR per group as in design section 4.
- Goal: no unmigrated call site left, so unattended runs do not print the deprecation notice. The persona file is NOT in this task (sub-task 7).
- Sized at `/iterate` time; filed at `estimation: 1` by convention.

## Closed (2026-12-12)

- Shipped in PRs #348 (docs), #349 (SKILL.md bodies), #350 (script strings, comments and bats assertions), #351 (`routines.default.yml`, `todo/evals`, eval fixtures), #352 (leftovers: `autopilot/*.md`, E3 epic). Claim: #347.
- Also fixed: E3 epic cite now points at `task/backlog.md` "Task metadata"; `task/verbs/claim.md` hud path is `../../hud/scripts/hud-lib.sh`.
- Kept as written on purpose:
  - Aliases, `_task/deprecated.sh` and its tests, `dev/JOURNAL/`, open and parked task files, `dev/ROADMAP.md` history, `dev/quality/skill-review-2026-09-28/`, `dev/docs/`.
  - The historical `/support -> /to-task` rename notes.
  - `agent-pairing/**` (incl. `SKILL.md`, `ci-failure.md`, `decisions.md`, `rituals.md`, `task-per-job.md`, the persona) and `tests/agent_pairing.bats` assertions on them: sub-task 7, owner-gated.
- `agent-pairing/routines.default.yml` is migrated (#351).
- Learned: `tests/todo-next.bats` and `todo_repo_flag.bats` fail on a machine with an active-repo pointer set (`CCXP_ACTIVE_REPO_FILE` unset); not caused by this task. Not filed.
- `todo/evals/evals.json` now overlaps `task/evals/evals.json`; alias removal at 8.0 can drop it.
- Quality probe: not applicable (mechanical string migration, no new logic).
- Follow-ups filed: none (the lint is sub-task 6).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, string-only migration; existing bats were the test
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats and lints run per PR, `/address-pr` gate x5
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, independent review findings fixed in #348, #349, #350, #351
