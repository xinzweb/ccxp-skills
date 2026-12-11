---
status: Done
estimation: 2
depends_on: [T20261125-255147]
source: split of T20261125-264487 (retire blocks), epic E3
related: T20261125-264487
description: queue-op stage and top, todo-sweep ordering, epic.sh, task-state.sh and migrate-task read dependants derived from depends_on, with the legacy blocks line as a warned fallback
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261125-361713: Queue consumers read derived dependants

## TLDR

- **Type**: feature
- **Problem**: five consumers still read the retired `blocks:` / `Blocked by` fields directly (`_queue/queue-op.sh:168`, `todo/scripts/todo-sweep.sh` `sw_violations`, `epic/scripts/epic.sh:244`, `_session/task-state.sh:187`, `migrate-task/scripts/migrate.sh:67`), so a task authored with only `depends_on:` is invisible to `/stage`, `/top`, sweep ordering, epic candidates, task-state and `/migrate-task`
- **Solution**: each reads `todo-deps` / `todo-dependants` from `todo/scripts/_lib.sh` (shipped by T20261125-255147, verified on `main` in `tests/todo-lib.bats`); the legacy `blocks:` line stays a warned fallback

## Problem

- Verified: `grep todo-dependants` on `main` before this change found no consumer outside `todo-next.sh` and `todo-deps.sh`.
- Reproduction: a task with `depends_on: [T..]` and no `Blocked by` status is not expanded by `/top`, not placed before by `/stage`, and not reordered by `/todo sweep`.

## Context

- Verified: `todo-deps` returns `depends_on` plus a legacy `Blocked by` status; `todo-dependants` returns its inverse and warns once per file with a legacy `blocks:` line (`todo/scripts/_lib.sh:49,88`).
- Verified: those helpers only read canonical ids (`T[0-9]{8}-[0-9]{6}`); some migrate-task fixtures use `T2-*` ids, so the status scan stays as a first pass there.

## Solution

- `queue-op.sh`: `qo_chain` walks `todo-deps` depth first (all deps, not only the first; cycle or over 10 hops = exit 4); `qo_frontmost_blocked` takes the frontmost queued id in `todo-dependants`.
- `todo-sweep.sh`: `sw_deps` = `Blocked by` ids plus `depends_on` ids (a `person:`/`ext:` wait keeps its old meaning); `sw_violations` also treats an old `blocks: [X]` on A as "X depends on A", with a warning.
- `epic.sh` candidates: `todo-deps`, `todo-legacy-blocks` and `todo-dependants` replace the `blocks` grep, both directions.
- `task-state.sh`: the chain adds `todo-deps` and `todo-dependants`; `set +e` after sourcing `_lib.sh` (the script is `set -uo pipefail` by design).
- `migrate.sh`: the source-side check and the target-side insert-before lookup use `todo-dependants`; the `Blocked by` status scan stays first for fixture ids.
- Doc text: `stage/SKILL.md`, `top/SKILL.md`, `todo/SKILL.md` sweep line.
- Alternatives rejected: a new shared awk reader per script (duplicates `_lib.sh`, drifts); removing the `blocks:` fallback now (repos on older plugin versions still carry it, retire later with the migrate command).

## Test plan

- [x] `tests/queue_op.bats`: depends_on chain, multi-dependency, cycle, stage before a depends_on dependant, legacy blocks fallback with stderr warning
- [x] `tests/todo_sweep.bats`: ORDER_VIOLATION from depends_on and apply, clean order, legacy blocks warning
- [x] `tests/epic.bats`, `tests/task-state.bats`, `tests/migrate_task.bats`: depends_on links, derived dependants, legacy fallback

## Done criteria

- [x] Each of the five consumers reads dependants derived from `depends_on` (`_queue/queue-op.sh` `qo_chain`/`qo_frontmost_blocked`, `todo/scripts/todo-sweep.sh` `sw_deps`/`sw_violations`, `epic/scripts/epic.sh` `epic-candidates`, `_session/task-state.sh` chain, `migrate-task/scripts/migrate.sh` `mt-blocking-check`/`mt-target-blocked-by`)
- [x] Legacy `blocks:` still reads, with a warning (`tests/queue_op.bats` legacy test, `tests/todo_sweep.bats` legacy test, `tests/task-state.bats` legacy test)
- [x] `/top` expands the `depends_on` chain (`tests/queue_op.bats` "expands a depends_on chain")
- [x] Skill text updated (`stage/SKILL.md`, `top/SKILL.md`, `todo/SKILL.md`)

## Closed (2026-12-10)

- Shipped in **PR #36** (design written in the implementation PR: the task text already prescribed the change).
- Met: all four done criteria; the five named bats files pass.
- Follow-ups: none.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, not invoked as a skill; tests were added alongside each change and run
- Verification (`superpowers:verification-before-completion`): no, checked by running the named bats files and the full suite
- Systematic debugging (`superpowers:systematic-debugging`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR
