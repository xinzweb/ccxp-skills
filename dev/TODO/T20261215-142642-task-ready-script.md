---
status: Design
estimation: 2
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: drive/scripts/task-ready.sh prints READY or NOT-READY, a one-line reason and a snapshot digest for one task, read-only; the shared check for /drive and the autopilot scanner
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-142642: Shared read-only readiness script task-ready.sh and its verdict contract

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: drive/scripts/task-ready.sh prints READY or NOT-READY, a one-line reason and a snapshot digest for one task, read-only; the shared check for /drive and the autopilot scanner

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: it only adds a script and a documented entry grammar; no caller changes.

## Solution

- `drive/scripts/task-ready.sh <T-id> [--root <dir>]`: three lines (`READY|NOT-READY`, `reason: ...`, `snapshot: <digest>`); exit 0, 1, 2, 3 as in the parent design section "The readiness script (S1)".
- Checks in order, first failure wins: live peer claim, typed or prose `Blocked by` wait (`todo-gated`), external `depends_on` entry (`pr:<n>` and `run:<id>` read through `gh`, others block), open task-id dependency (names the first free leaf), else `READY`.
- A fact it cannot read counts as met and the snapshot records `unread` (fails open). No foreign `target-repo` rule here.
- Snapshot: task file without `claimed_*`, dependency presence, `pr:`/`run:` states, live-peer flag, remote `t<digits>*` branch heads except `-claim` and `-release` (`git ls-remote` through `_gh/git.sh`).
- Document the `pr:<n>` and `run:<id>` entry grammar in `todo/scripts/_lib.sh` comments and `repo-conventions/templates/task.md`.

## Test plan

- [ ] `tests/drive_task_ready.bats`: one fixture repo per case from `mktemp -d` (cd in, check `pwd`): each check, the three-line contract and exit codes, snapshot stable on a re-run, changed by each input, unchanged by a claim then release, `unread` fail-open.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] The script exists and honors the contract: `tests/drive_task_ready.bats`, `drive/scripts/task-ready.sh`.
- [ ] The `pr:`/`run:` grammar is documented: `todo/scripts/_lib.sh`, `repo-conventions/templates/task.md`.
- [ ] Read-only: `tests/drive_task_ready.bats` asserts the fixture tree and `git status` are unchanged after every run.
- [ ] `claude plugin validate .` shows zero warnings.
