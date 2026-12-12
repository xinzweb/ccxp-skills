---
status: Done
estimation: 1
type: feature
depends_on: [T20261212-134335]
source: design T20261212-346021 (PR #334), sub-task 2
related: T20261212-346021
description: task router 2/7: list, next, sweep, hub verbs
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-547054: task router 2/7: list, next, sweep, hub verbs

## TLDR

- **Type**: feature
- **Problem**: `todo/SKILL.md` is 20.6 KB; any of `list`, `next`, `sweep`, `hub` loads all four (`wc -c todo/SKILL.md`, verified before the change).
- **Solution**: four verb files under `task/verbs/`, shared queue/metadata reference in `task/backlog.md`, `/todo` becomes a deprecated alias forwarding by first word.

## Problem

- Parent design T20261212-346021 (PR #334), "Proposed sub-tasks" item 2; sub-task 1 (router core, `_task/deprecated.sh`) is merged.
- Evidence: before the change `todo/SKILL.md` held the queue format, the metadata schema and all four workflows in one file (verified, 20645 bytes).

## Context

- Alias recipe: `_task/README.md`; router pattern: `task/SKILL.md`, `task/verbs/new.md`.
- Scripts stay under `todo/scripts/` and `todo/hub.md` stays (design section 2: scripts move only at 8.0).

## Solution

- Cut `todo/SKILL.md` into `task/verbs/{list,next,sweep,hub}.md` (`git` history: the body moves with edits to `/task` names only).
- Shared reference (queue format + metadata schema) goes to `task/backlog.md`, linked by `list`, `next`, `sweep`; refs to `todo/SKILL.md` "Task metadata" (`lifecycle.md`, `dev/guidelines.md`, templates, `ipm`, `repo-conventions`) repointed.
- `todo/SKILL.md` is a thin alias: verb = first word (empty = `list`), runs `_task/deprecated.sh todo <verb>`, then loads the verb file.
- Alternatives rejected: inline the shared reference into every verb file (duplicates 6 KB three times); leave it in `todo/SKILL.md` (the alias would stay heavy and be deleted at 8.0 with the schema in it).

## Test plan

- [x] `bats tests/task_router.bats` covers the four router rows, the `/todo` alias contract (thin, forwards, exact notice) and the moved script paths (verified locally, 101 related tests green).
- [x] `skill_score.py --check` and `--coverage-check` pass (verified locally).

## Done criteria

- [x] Four verb files exist and each loads alone: `tests/task_router.bats` "task router lists list/next/sweep/hub".
- [x] `/todo` forwards by first word with the notice: `todo/SKILL.md` step 2, `tests/task_router.bats` "todo alias forwards".
- [x] `todo/hub.md` and scripts untouched in place: `tests/task_router.bats` "moved verb files keep the script paths".

## Closed (2026-12-12)

- Shipped in the implementation PR for this task (list, next, sweep, hub verbs, `/todo` alias, `task/backlog.md`).
- Follow-ups: none; call-site migration is sub-task 5 of the parent.

## Skills invoked

- `/skill-conventions`, `/drive`, `/address-pr`; TDD: tests written with the change (bats).
