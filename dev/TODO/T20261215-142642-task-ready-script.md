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

## Context

- Design approved in the parent: T20261215-188784 section "The readiness script (S1)" (merged in PR #555); this file adds the anchors and the build notes.
- Today `/drive` claims first (`drive/scripts/claim-pr.sh`) and `preflight.sh` only reads claim and freeze state (`drive/scripts/preflight.sh`, "Gates"); nothing reads dependencies, external entries or branch state before the claim.
- Reusable read-only pieces (verified): `todo-gated`, `todo-external`, `todo-deps`, `todo-claim-state` in `todo/scripts/_lib.sh`; `todo-deps.sh leaf`; `_gh/gh.sh` and `_gh/git.sh` for the network reads (the repo lint forbids bare network `gh` and `git` in skills).
- Test helpers (verified): `tests/test_helper.bash` (`make_fixture_repo`, `isolate_claimant_state`), the fixture style of `tests/drive_claim_pr.bats`.

## Alternatives considered and rejected

- Extend `preflight.sh` with these checks: it is the claim-and-freeze gate with a fixed verdict table and exit codes other callers read; a separate script keeps its contract and gives the scanner a stateless call.
- Print JSON: three plain lines need no `jq` in the caller and read well in a transcript; the snapshot is one opaque token.
- Read `pr:` and `run:` through the REST API directly: `gh api` via `_gh/gh.sh` follows the same account rules as the rest of the repo.

## Root cause

- Not a bug: the gap is structural. `/drive` was written claim-first (the claim PR is the lock), so a task that cannot move still costs a claim PR and leaves a claim behind; holds (T20261124-989194) were the later patch. The parent task records the owner's decision to check first.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `drive/scripts/task-ready.sh` | new | the readiness script |
| `tests/drive_task_ready.bats` | new | its tests |
| `todo/scripts/_lib.sh` | comments near `todo-external` | document the `pr:`/`run:` entry grammar |
| `repo-conventions/templates/task.md` | `depends_on` comment | the same grammar for task authors |

## Test plan

- [ ] `tests/drive_task_ready.bats`: one fixture repo per case from `mktemp -d` (cd in, check `pwd`): each check, the three-line contract and exit codes, snapshot stable on a re-run, changed by each input, unchanged by a claim then release, `unread` fail-open.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] The script exists and honors the contract: `tests/drive_task_ready.bats`, `drive/scripts/task-ready.sh`.
- [ ] The `pr:`/`run:` grammar is documented: `todo/scripts/_lib.sh`, `repo-conventions/templates/task.md`.
- [ ] Read-only: `tests/drive_task_ready.bats` asserts the fixture tree and `git status` are unchanged after every run.
- [ ] `claude plugin validate .` shows zero warnings.
