---
status: Done
estimation: 2
source: split of T20261125-264487 (retire blocks), epic E3
related: T20261125-264487, T20261124-320024
description: Shared reader derives dependants from the inverse of depends_on; legacy blocks lines are read with a warning; Unblocks, lint, template and docs follow
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261125-255147: Derived dependants reader, compat warning, core docs

## Problem

- **Type**: feature
- `todo-next.sh:150` prints `Unblocks:` straight from the `blocks:` line; `todo/scripts/_lib.sh` has `todo-deps` (a task's own dependencies) but no inverse.
- Do: add `todo-dependants <id> [todo-dir]` to `_lib.sh` (every task whose `todo-deps` names the id, plus ids from the id's own legacy `blocks:` line, deduplicated, with one stderr warning per file carrying `blocks:`); use it for `Unblocks:` in `todo-next` and `todo-list`.
- Lint: `blocks` stays allowed but warns (deprecated, run `todo-deps.sh migrate`), never fails; update the template, `new-task`, `todo/SKILL.md`, `lifecycle.md`, `repo-conventions/SKILL.md`, E3 epic wording.
- Tests: `tests/todo-lib.bats` (derived dependants, dedup, legacy blocks merged, warning on stderr), `tests/todo-next.bats`, lint tests.

## Closed (2026-12-10)

- Shipped in commit 6d4c141 (`feat(todo): derive dependants from depends_on, read legacy blocks with a warning`, T20261125-255147), already on `main`; the task was never closed.
- Verified: `todo-dependants` in `todo/scripts/_lib.sh`, `Unblocks:` in `todo-next.sh`, lint warning `warn_blocks` in `repo-conventions/scripts/lint_tasks.py`, template/new-task/todo/lifecycle/repo-conventions/E3 wording updated.
- Tests: `tests/todo-lib.bats`, `tests/todo-next.bats` (44-45) pass; lint test added in `test_lint_tasks.py`.
- Follow-ups: none.

## Skills invoked

- TDD: no, close-only (work shipped earlier)
- Verification: yes, existing tests rerun
- Systematic debugging: no
- Receiving code review: no
