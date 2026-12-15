---
status: Open
estimation: 2
type: chore
related: T20261212-346021
source: design T20261212-346021, section 3 and Release and version; filed by T20261212-197892
description: 8.0.0 only: delete the eight deprecated task skill aliases and their deprecation helper
---

# T20261212-146673: Remove the deprecated task skill aliases in 8.0.0

## Problem

- The task router (`/task <verb>`, design T20261212-346021) kept the old skill names as deprecated aliases that print a notice: "it will be removed in the next major release".
- This task carries that promise so it is tracked, not forgotten.
- Parked on purpose: removal is a MAJOR change (guidelines SemVer rubric: renaming or removing a skill breaks old invocations). It is picked up only when 8.0.0 is being cut, not before.

## Scope

- Delete the eight alias directories: `new-task/`, `migrate-task/`, `to-task/`, `todo/`, `top/`, `bottom/`, `stage/`, `claim/`.
  - Their scripts (`todo/scripts/`, `top/scripts/`, `bottom/scripts/`, `stage/scripts/`, `migrate-task/scripts/`) move into `task/scripts/` first (design Q5); fix every path and test that names them.
- Delete `_task/deprecated.sh` (and its README entry) and its tests in `tests/task_router.bats`.
- Remove the `todo/evals/evals.json` overlap with the `task` evals.
- Remove the alias entries from `repo-conventions/scripts/task_aliases_exempt.json` (the alias `SKILL.md` and alias-owned script globs, `_task/deprecated.sh`, `tests/task_router.bats`); the lint then guards the old names with no alias exemption left. The persona entry is permanent and stays.
- Drop the "Renamed in 7.9" README section and the alias rows; add the removal to the 8.0.0 release note.
- Drop `to-task` from `hooks/ask-skills.txt` (the `task:track` entry stays).

## Done criteria

- No alias directory and no `_task/deprecated.sh` remain; `lint_task_aliases.py --all` passes with no alias exemptions.
- Full bats and the skill score ratchet pass.
- Shipped in the 8.0.0 MAJOR bump only.

## Trigger

- Registry row `task-aliases` in `dev/DEPRECATIONS.md` is the machine-checked trigger: removal in 8.0.0.
- The row is deleted in the PR that closes this task (`upgrades.md` section 2).
