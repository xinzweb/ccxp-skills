---
status: Done
estimation: 2
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Schema step: depends_on accepts external condition entries; needs: still read; migrate moves needs into depends_on
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-215356: depends_on holds external conditions: lint, reader, migrate pass

## TLDR

- `depends_on:` now lists task ids and external conditions alike (`human`, `vpn`, `owner-decision`, `person:<alias>`, `ext:<text>`); the lint, a shared reader and the migrate script follow.
- `needs:` is still read (reader `todo-external`, `todo-gated` unchanged) and linted, with a deprecation warning; `todo-deps.sh migrate` moves it into `depends_on`.
- Gate, pick, /drive chase and HUD are the next three sub-tasks of T20261211-168622; migrate must not run on live task files before the gate step lands.

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." No category split in the schema.
- Before this change `repo-conventions/scripts/lint_tasks.py` (`check_depends_on`) rejected any non-id entry and the migrate pass wrote `needs:` for `status: Blocked by person:/ext:` forms (`todo/scripts/todo_deps_migrate.py`, old second pass).

## Context

- The three live readers keep working: `todo-deps` returns ids only (`grep -oE` of ids, `todo/scripts/_lib.sh`), so external entries in `depends_on` never become chain nodes; `todo-gated` still reads only `needs:` until T20261211-351336.
- Verified: `bats tests/todo-deps.bats tests/todo-lib.bats tests/todo-next.bats tests/autopilot_state.bats` pass (255 tests); `python3 -m unittest test_lint_tasks` passes (91 tests).

## Solution

- Lint: `check_condition_entry` in `repo-conventions/scripts/lint_tasks.py` is the one entry rule for `depends_on` and `needs`; `warn_needs` nudges toward `depends_on`.
- Reader: `todo-external` in `todo/scripts/_lib.sh` prints non-id `depends_on` entries then legacy `needs:` items, de-duplicated.
- Migrate: `todo_deps_migrate.py` writes `Blocked by person:/ext:` into `depends_on`, and a third pass moves `needs:` into `depends_on` (idempotent; free-text `depends_on` is left alone and reported).
- Template: `repo-conventions/templates/task.md` documents the single field.
- Alternatives rejected:
  - Keep `needs:` for conditions: the owner's d101 asks for one field.
  - Make `todo-deps` return conditions as chain nodes: they have no task file, so the leaf walk would break; the gate step handles them separately.

## Root cause

- Not a bug: `needs:` was introduced as a separate field for human-only waits (`todo/scripts/_lib.sh` todo-needs); d101 retires the split.

## Repo file references

| File | Change |
|---|---|
| `repo-conventions/scripts/lint_tasks.py` | depends_on accepts conditions, `warn_needs` |
| `todo/scripts/_lib.sh` | `todo-external` |
| `todo/scripts/todo_deps_migrate.py` | writes depends_on, needs pass |
| `repo-conventions/templates/task.md` | field docs |

## Test plan

- [x] `repo-conventions/scripts/test_lint_tasks.py`: conditions accepted, bad entries fail, `needs:` warns.
- [x] `tests/todo-lib.bats`: `todo-external` output and de-duplication.
- [x] `tests/todo-deps.bats`: migrate moves `needs:` and typed Blocked by forms into depends_on, idempotent.

## Done criteria

- [x] Lint accepts external conditions in depends_on: `repo-conventions/scripts/test_lint_tasks.py` test_depends_on_holds_external_conditions.
- [x] One shared reader: `tests/todo-lib.bats` todo-external test.
- [x] Migrate moves `needs:` into `depends_on`: `tests/todo-deps.bats` "migrate: needs moves into depends_on".
- [x] Old files still read: `tests/todo-next.bats`, `tests/autopilot_state.bats` unchanged and green.

## Closed (2026-12-11)

- Shipped in the PR carrying this journal entry (schema step of T20261211-168622).
- Follow-ups are the already-filed sub-tasks T20261211-351336, T20261211-203504, T20261211-372251; dropping the `needs:` reader after one release is tracked in T20261211-372251.
- Not run: the migrate pass on live task files (held until T20261211-351336).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (tests updated with the change)
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs listed above
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
