---
status: Done
estimation: 3
related: T20261124-177980, T20261215-206625, T20261211-503774
source: epic E3 sub-task (e) follow-up, filed by T20261124-158321
description: remove the Blocked by status value and the compat reader after the one-minor-release deprecation window
claimed_by:
claimed_role:
scheduled: 2026-12-07
claimed_session:
---

# T20261211-125733: Remove `Blocked by` status and the compat reader

## TLDR

- **Type**: chore (removal, MAJOR: 8.0.0)
- **Problem**: registry row `blocked-by` is due at 8.0.0; `release-checklist.sh 8.0.0` lists it.
- **Solution**: delete the `Blocked by` status and every reader of it (and of the legacy `blocks:` line), its tests and docs, then the registry row.
- **Decision**: the gate is met. The migration (T20261124-177980) has run in every consumer repo the home session may touch (pointer PR 887, lawyer PR 272, mirror PR 5; no `status: Blocked by` or `needs:` left on their default branches, checked 2026-12-16). The owner chose the order: "A: migrate first, then release". The old `depends_on: [T20261124-177980]` is dropped (that task moved to the work side and its migration of the work-side repo is a separate reply the release waits on, not this removal).

## Problem

- Epic E3 (`dev/EPICS/E3-dependency-chain.md`) rollout (e): `Blocked by` was deprecated for one minor release, then removed.
- `dev/DEPRECATIONS.md:7` (row `blocked-by`) says `remove in` 8.0.0; `bash migrate/scripts/release-checklist.sh 8.0.0` prints it under "Due".
- Readers still alive before this change: `task/scripts/_lib.sh` (`todo-deps` status branch, `todo-gated`, `todo-legacy-blocks`, the `Blocked by` clause of `todo-dependants`), `task/scripts/todo-sweep.sh` (`sw_blockers`, `sw_unblocked_ids`, UNBLOCK), `repo-conventions/scripts/lint_tasks.py` (`check_blocked_by`, `lint_blocked_by`, `check_typed_blockers`, `warn_blocked_by`, `"blocked"` in `STATUS_TOKENS`), `hud/scripts/hud-lib.sh` (`_sl-queue-json`), `task/scripts/task_query.py` (`waiting_on`), plus smaller ones in `queue-op.sh`, `task-state.sh`, `todo-next.sh`, `todo-list.sh`, `todo-hub.sh`, `migrate.sh`, `epic-status.sh`, `task-ready.sh`, `autopilot-state.sh`, `actions/sync-tasks/sync.py`.

## Decision record

- Owner, 2026-12-16, on releasing 8.0.0: "release ccxp", then "A: migrate first, then release". It settles the wait on consumer migration and the question of Q3 of T20261215-206625 for this row (`remove in` 8.0.0 stands).
- Gate evidence (read-only, `gh api` tarball of each default branch): `grep -E '^(status:.*Blocked by|needs:)' dev/TODO dev/PARKING` finds nothing in 75033us/pointer, 75033us/lawyer and 75033us/mirror.
- The work-side repo synx-data-labs/synxdb-build-pipeline is migrated by the work session; the home session writes nothing in Synx repos. The release waits on that reply, not this task.

## Scope

- Delete the `Blocked by` status: `STATUS_TOKENS` loses `"blocked"`; a `status: Blocked by ...` now fails the per-file lint with a pointer to `depends_on`. A person or outside party is a `person:` or `ext:` entry of `depends_on:` (already supported, `check_condition_entry`).
- Delete the readers: `todo-deps` reads `depends_on` only; `todo-dependants` no longer scans status or `blocks:`; `todo-legacy-blocks` goes; `todo-gated <task-file>` gates on external `depends_on` entries and `needs:` only (the `<status>` argument is gone).
- Delete the sweep path: `sw_blockers`, `sw_unblocked_ids`, `UNBLOCK` (plan and apply phase 2), the `blocks:` ordering branch of `sw_violations`.
- Delete the lint passes keyed on the status: `check_blocked_by`, `lint_blocked_by`, `check_typed_blockers`, `warn_blocked_by`, `legacy_blocker_ids`, `dependency_ids`. Keep the `blocks:` lint warning (a stray line still gets a nudge) and the `blocked-by:` free-text key.
- HUD: the queue bucket `blocked` is an open `depends_on` only; no `Blocked by` clause, no `blocks:` scan.
- `task-query --waiting-on` reads `person:` entries of `depends_on:` instead of the status.
- Keep `todo-deps.sh migrate` (and `todo_deps_migrate.py`): it is the tool a repo with leftover legacy data runs; it reads the old shapes by design.
- Docs: `lifecycle.md`, `task/backlog.md`, `task/verbs/*.md`, `task/hub.md`, `hud/README.md`, `hud/HELP.md`, `drive/SKILL.md`, `autopilot/SKILL.md`, `ccxp/SKILL.md`, `epic/SKILL.md`, `iterate/SKILL.md`, `actions/lint-tasks/README.md`, `repo-conventions/templates/*`, `dev/guidelines.md`.
- Registry: delete row `blocked-by` from `dev/DEPRECATIONS.md`.
- Follow-up decision (2026-12-16, owner "L385 yes", after the work session found four synxdb-team task files with `status: Blocked — <prose>`):
  - Finding: that form was never the legacy `Blocked by` form. Before the removal the lint read it as a known `blocked` status with a prose suffix (7.16.0 lints a fixture clean), and without a task id in the prose no reader derived a dependency or a gate from it (the epic status line and the Project board mapped it to Blocked, which still holds). With a `T<id>` in the prose, 7.16.0 read the status as a legacy dependency (`legacy_blocker_ids`) and checked the id against the board; that reading is gone on purpose, so a plain `Blocked — see T<id>` is now inert (a task that must wait on a task uses `depends_on`).
  - The first removal PR wrongly rejected every status starting with `blocked`. Fixed in the follow-up PR: `blocked` is a known status again, only `Blocked by ...` is a lint error, `epic-status.sh` buckets `Blocked*` again; tests cover `Blocked — prose`, `Blocked: ...`, `Blocked (...)`, a bare `Blocked`, and an id in the prose.
  - `todo-deps.sh migrate` needs no change: `Blocked — <prose>` is valid and stays as written. The release notes say only the `Blocked by` form is removed.
  - An unmigrated frontmatter `blocked-by:` key (for example synxdb-devenv-launcher PR 28) is tolerated in 8.0.0: `blocked-by` stays on the lint allowlist, nothing warns or rejects, and no scheduling reader uses it (only `task-state.sh` and `epic candidates` show its ids as related); `todo-deps.sh migrate` moves it into `depends_on` whenever the repo runs it.
- Not touched: `actions/sync-tasks/sync.py` keeps its Project-board `Blocked` status-option mapping (a mirror of an external board); its `extract_blockers` no longer reads the status.

## Solution

- Step 1, tests first for the new contract: `todo-lib.bats`, `todo-deps.bats`, `todo_sweep.bats`, `task_query.bats`, `test_lint_tasks.py` assert that a `Blocked by` status is no longer read (lint error, no dependency edge, no gate).
- Step 2, delete the readers listed in Scope; keep every `depends_on` path untouched.
- Step 3, docs and registry row.
- Alternatives rejected:
  - Keep the typed `Blocked by person:` / `ext:` wait as a status: the task text removes the status value as a whole, and `depends_on` already carries `person:` and `ext:` entries, so a second form is the duplication E3 set out to remove.
  - Keep the legacy `blocks:` reader one more release: the task text lists it, `blocks:` was retired in T20261125-264487 and `todo-deps.sh migrate` already rewrote every known repo.
  - Reject a leftover `blocks:` line in lint: only a warning today; an error would fail an unrelated PR in a repo that never migrated.

## Test plan

- [x] `bats` on the touched files: `todo-lib`, `todo-deps`, `todo_sweep`, `todo-next`, `todo-list`, `todo_hub`, `task_query`, `queue_op`, `migrate_task`, `task-state`, `epic`, `epic-status`, `epic_remote`, `hud_lib`, `hud_data`, `hud_queue_source`, `autopilot_state`, `drive_task_ready`; then the full `tests/`.
- [x] `python3 -m unittest test_lint_tasks` (repo-conventions/scripts) and `test_sync` (actions/sync-tasks).
- [x] `python3 repo-conventions/scripts/lint_deprecations.py --all .` and `lint_tasks.py --all .` on this repo.
- [x] `bash migrate/scripts/release-checklist.sh 8.0.0` no longer lists `blocked-by` under Due.

## Done criteria

- [x] No reader of `status: Blocked by` or `blocks:` remains outside `todo-deps.sh migrate` and the lint warning. (test: `tests/todo-lib.bats`, `tests/todo-deps.bats`, `tests/todo_sweep.bats`, `repo-conventions/scripts/test_lint_tasks.py`)
- [x] A `Blocked by` status is a lint error that names `depends_on`. (test: `test_lint_tasks.py::test_blocked_by_status_is_rejected_with_a_pointer_to_depends_on`)
- [x] Docs name `depends_on` only. (`git grep -n 'Blocked by' -- lifecycle.md task hud drive` shows only removal notes and the migrate tool)
- [x] Registry row `blocked-by` gone and the checklist stops listing it. (test: `release-checklist.sh 8.0.0`)
- [x] Shipped in the 8.0.0 MAJOR bump only. (`dev/DEPRECATIONS.md:7` before this PR; the bump is the release job, not this task)

## Trigger

- Registry row `blocked-by` in `dev/DEPRECATIONS.md` is the machine-checked trigger: removal in 8.0.0.
- The row is deleted in the PR that closes this task (`upgrades.md` section 2).

## Closed (2026-12-16)

- Shipped in the PR that moves this file to `dev/JOURNAL/` (xinzweb/ccxp-skills); registry row `blocked-by` deleted in the same PR, `release-checklist.sh 8.0.0` no longer lists it (`needs-key` stays due with T20261211-503774).
- Met:
  - No reader of `status: Blocked by` or `blocks:` remains outside `todo-deps.sh migrate` and the `blocks:` lint warning; a `Blocked by` status is a lint error naming `depends_on`.
  - The touched bats files and `test_lint_tasks.py` / `test_sync.py` pass; repo lints (identifiers, aliases, deprecations, skill score and coverage ratchets, memory-lint, markdown) pass.
- Quality regression (file_loc,design_score): the probe sums the whole touched files (73 files, including rewritten bats fixtures and the new rm-and-rewrite of docs), and the new `todo_sweep`/`queue_op` fixtures added lines while the readers shrank; design score 81 clears the 70 gate and sits one point under the previous record.
- Behaviour changes worth knowing: `todo-gated` takes the task file only; `task-query --waiting-on` reads `person:` entries of `depends_on`; `epic.sh plan` skips a task whose `depends_on` names an open task; `todo-next` has no stale-blocker callout.
- Not touched: `actions/sync-tasks/sync.py` keeps its Project-board option mapping for a `Blocked` status.
- Release notes line for 8.0.0 "Removed": the `Blocked by ...` status form (task ids and typed `person:` / `ext:` waits; a plain `Blocked — <prose>` status still passes) and every reader of it, plus the legacy `blocks:` reader; use `depends_on:` (`person:<alias>`, `ext:<text>` entries for people and outside waits). Repos that still carry old lines run `todo-deps.sh migrate` (the tool stays). Breaking: a `status: Blocked by ...` now fails the task lint.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, a removal; the existing bats and the rewritten gone-checks act as the gate.
- Verification (`ccxp-skills:verification-before-completion`): yes, fresh bats runs plus lints before the PR.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): see the PR.
