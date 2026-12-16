---
status: Design
estimation: 2
type: chore
related: T20261212-346021
source: design T20261212-346021, section 3 and Release and version; filed by T20261212-197892
description: 8.0.0 only: delete the eight deprecated task skill aliases and their deprecation helper
claimed_by: cc1-9f320372:77a48f74a9cea6b8
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261212-146673: Remove the deprecated task skill aliases in 8.0.0

## TLDR

- **Type**: chore
- **Problem**: the eight deprecated task aliases and `_task/deprecated.sh` are due for removal in 8.0.0 (registry row `task-aliases`); `release-checklist.sh 8.0.0` lists the row as due.
- **Solution**: move the live scripts into `task/scripts/`, delete the alias skills, the helper, their tests and exemptions, then delete the registry row.
- **Decision**: owner, 2026-12-16, "L73 major": the next release is 8.0.0 and this removal ships in it. Unparked from `dev/PARKING/` for that reason; no design PR fork, the decision is the owner's.

## Problem

- The task router (`/task <verb>`, design T20261212-346021) kept the old skill names as deprecated aliases that print a notice: "it will be removed in the next major release".
- This task carries that promise so it is tracked, not forgotten.
- It was parked until 8.0.0 was being cut: removal is a MAJOR change (guidelines SemVer rubric: renaming or removing a skill breaks old invocations). The owner chose 8.0.0 on 2026-12-16 ("L73 major"), so it is unparked.

## Scope

- Delete the eight alias directories: `new-task/`, `migrate-task/`, `to-task/`, `todo/`, `top/`, `bottom/`, `stage/`, `claim/`.
  - Their scripts (`todo/scripts/`, `top/scripts/`, `bottom/scripts/`, `stage/scripts/`, `migrate-task/scripts/`) move into `task/scripts/` first (design Q5); fix every path and test that names them.
- Delete `_task/deprecated.sh` (and its README entry) and its tests in `tests/task_router.bats`.
- Remove the `todo/evals/evals.json` overlap with the `task` evals.
- Remove the alias entries from `repo-conventions/scripts/task_aliases_exempt.json` (the alias `SKILL.md` and alias-owned script globs, `_task/deprecated.sh`, `tests/task_router.bats`); the lint then guards the old names with no alias exemption left. The persona entry is permanent and stays.
- Drop the "Renamed in 7.9" README section and the alias rows; add the removal to the 8.0.0 release note.
- Drop `to-task` from `hooks/ask-skills.txt` (the `task:track` entry stays).

## Solution

- Step 1, move first (design T20261212-346021 Q5; verified: `todo/scripts/` holds the live readers `_lib.sh`, `todo-next.sh`, `todo-deps.sh`, `todo-sweep.sh`, `hub-*.sh`, `task_query.py`; 96 files name `todo/scripts`):
  - `git mv` `todo/scripts/*`, `top/scripts/top.sh`, `bottom/scripts/bottom.sh`, `stage/scripts/stage.sh`, `migrate-task/scripts/migrate.sh` into `task/scripts/`; `todo/hub.md` into `task/hub.md`.
  - Rewrite the path in every live file (skills, scripts, tests, docs, open task files); `dev/JOURNAL/**`, `dev/quality/**` snapshots stay as history.
  - Fix the paths built from the skill dir name, not just the literal strings: `_session/migrate-isolation.sh` (`../todo/scripts/`), `_session/task-state.sh`, `pin/scripts/pin.sh` (`$PIN_ROOT/todo/scripts/`), `biz-review/scripts/biz_review.py:134` (path built from the pieces `"todo", "scripts"`, invisible to a literal grep), and the `top`/`bottom`/`stage` wrappers' `../../_queue/queue-op.sh` hop (same depth after the move, so it stays).
- Step 2, delete: the eight alias dirs (what is left of them), `_task/deprecated.sh` and its README entry, `todo/evals/`, the deprecated-notice tests in `tests/task_router.bats`.
- Step 3, lint and docs:
  - Empty the alias entries of `repo-conventions/scripts/task_aliases_exempt.json` (the persona entry and the permanent history entries stay) and fix `test_lint_task_aliases.py` fixtures that point at deleted files.
  - Drop the README "Renamed in 7.9" section and alias rows, `to-task` from `hooks/ask-skills.txt`, then the registry row `task-aliases` in `dev/DEPRECATIONS.md`.
- Alternatives rejected:
  - Leave the scripts in `todo/` and delete only the SKILL.md: leaves a skill-less directory named after a removed skill; the task text (Q5) already settled the move.
  - Keep a `todo` shim for old script paths: a removal that keeps the old path is not a removal.

## Test plan

- [ ] `bats tests/` (the touched files first: `task_router`, `todo-*`, `queue_op`, `migrate_task`, `hub_lint`, `todo_sweep`, `task_query`, `autopilot_state`, `repo_active`, `todo_repo_flag`).
- [ ] `python3 repo-conventions/scripts/lint_task_aliases.py --all .` and `test_lint_task_aliases.py`, `lint_deprecations.py --all .`.
- [ ] `bash migrate/scripts/release-checklist.sh 8.0.0` no longer lists `task-aliases`.
- [ ] `grep -rn "todo/scripts\|top/scripts\|stage/scripts\|bottom/scripts\|migrate-task/scripts"` outside `dev/JOURNAL`, `dev/quality`, `dev/PARKING`, this task file and the deliberate old-name fixtures in `repo-conventions/scripts/test_lint_task_aliases.py` finds nothing, and neither does `grep -rn '"todo", "scripts"'` (open `dev/TODO` files get the path rewritten too).

## Done criteria

- [ ] No alias directory and no `_task/deprecated.sh` remain; `lint_task_aliases.py --all` passes with no alias exemptions. (test: `lint_task_aliases.py --all .`, `test_lint_task_aliases.py`)
- [ ] Full bats and the skill score ratchet pass. (test: `bats tests/`, CI `tests.yml`)
- [ ] Registry row `task-aliases` gone and the checklist stops listing it. (test: `release-checklist.sh 8.0.0`)
- [ ] Shipped in the 8.0.0 MAJOR bump only. (`dev/DEPRECATIONS.md:7`: `remove in` 8.0.0; the bump is the release job, not this task)

## Trigger

- Registry row `task-aliases` in `dev/DEPRECATIONS.md` is the machine-checked trigger: removal in 8.0.0.
- The row is deleted in the PR that closes this task (`upgrades.md` section 2).
