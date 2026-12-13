---
status: Done
estimation: 1
source: dispatcher job #7, 2026-12-13 (PR #394 / T20261213-344543)
related: T20261213-175629
type: bug
description: /address-pr ownership gate returns owned:<dead claimant> from a stale claimed_by on the PR head branch when the task was closed on main
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-112469: pr-owner reads a stale claim from the PR branch when the task is closed on main

## TLDR

- **Type**: bug
- **Problem**: `_tc_pr_owner` (`_session/task_claim.sh`) reads a stale `claimed_by` from the PR head branch when the task is journaled on `main` (verified: PR #394 refused as `owned:<dead>`).
- **Solution**: when the task is closed on `main`, skip the head-branch fallback; answer `untracked` (amendment or own PR) else `unknown`. Head fallback stays only for tasks absent from `main` entirely.

## Problem

- **Type**: bug
- **Symptom**: `/address-pr`'s entry gate (`address-pr/scripts/entry-gate.sh`) refused to merge PR #394 with `owned:cc1-9f320372:4429f72e33ced9ef`.
  - That claimant is a finished job's removed worktree, so the claim is dead.
  - Task T20261213-344543 was claimed at branch time, then closed and journaled on `main` with `claimed_by` cleared; the PR branch still carried the old claim.
- **Workaround used**: rebase the PR branch onto `origin/main`; the gate then read `untracked`.
- **Likely cause** (`_session/task_claim.sh`, `_tc_pr_owner`, ~line 1042):
  - The task file is no longer under `<open-dir>/` on `main` (moved to `dev/JOURNAL/`), so `_tc_resolve_task_location` fails.
  - The same-repo fallback `_tc_resolve_task_location_head` then finds the stale open-task copy on the PR head branch and reads its `claimed_by` (`via_head=1`).
  - The closed-on-main checks (`_tc_pr_is_journal_amendment`, `_tc_pr_own_on_closed_task`, T20261213-175629) only run when the head lookup also fails, so they never get a chance here.
- **Expected**: task state (location open vs JOURNAL, status, `claimed_by`) is read from `origin/main`, not the branch copy.
  - If the task is journaled on `main`, the verdict is `untracked` (or the closed-task path) regardless of the branch's stale file.
  - Alternative: treat a branch copy that differs from `main` as stale.
  - The head-branch fallback stays only for tasks genuinely absent from `main` (the `new` case, T20260918-404944).
- **Done when**: the repro below is a passing bats test and PR #394-style PRs merge without a rebase.

## Repro idea (bats, synthetic repo)

- Extend `tests/task_claim.bats` (stub the I/O seams as the existing `pr-owner:` tests do around line 715), or build a local bare "origin" repo:
  - On `main`: `dev/JOURNAL/2026-12-13-T<id>-slug.md` exists, no `<open-dir>/T<id>-*.md`.
  - On branch `t<id>-slug`: `<open-dir>/T<id>-slug.md` with `claimed_by: cc1-deadbeef:0123456789abcdef`.
  - PR title or body links `T<id>`; PR author is the current gh user.
- Assert `_tc_pr_owner <pr>` prints `untracked`, not `owned:cc1-deadbeef:0123456789abcdef`.
- Regression guards:
  - Task absent from both `main` TODO and JOURNAL, present only on the head branch, unclaimed: still `new`.
  - Task live in `main` TODO claimed by another session: still `owned:<by>`.

## Root cause

- `_tc_pr_owner` (`_session/task_claim.sh`, `_tc_resolve_task_location` failure branch) fell back to `_tc_resolve_task_location_head` whenever the open-dir lookup on `main` failed, and a journaled task also fails that lookup (verified by reading the function).
- The closed-on-main checks (`_tc_pr_is_journal_amendment`, `_tc_pr_own_on_closed_task`) only ran when the head lookup failed too.
- Archaeology: the head fallback arrived with T20260918-404944 (new-task PRs); the closed-task checks with T20261207-165038 and cffec3f (T20261213-175629). Oversight in ordering, not a deliberate choice (assumed: no design note says otherwise).

## Solution

- New helper `_tc_task_is_closed <id>`: 0 only when the task's file is in the journal dir on `main`; any API failure returns 1 (pre-existing path unchanged).
- In `_tc_pr_owner`, `_tc_task_is_closed` is consulted before the head lookup; closed routes to the existing amendment/own-PR checks (`untracked` or `unknown`).
- Alternatives rejected:
  - Treat a head copy that differs from `main` as stale: still reads an unverifiable branch file, and cannot tell a stale copy from a legitimate new task.
  - Rebase the PR branch (the workaround): pushes the cost to every PR and hides the gate bug.

## Test plan

- [x] Own PR, task journaled on main, stale head claim -> `untracked` (`tests/task_claim.bats`, "PR 394 shape").
- [x] Another author, same shape -> `unknown`, never `owned:<stale>`.
- [x] Existing `new` / `owned` head-fallback tests still pass with `_tc_task_is_closed` stubbed false.

## Done criteria

- [x] Repro is a passing bats test: `tests/task_claim.bats` "pr-owner: task journaled on main, head branch has a stale open-task claim, own PR -> untracked (PR 394 shape)".
- [x] Foreign-author guard: `tests/task_claim.bats` "stale head claim, another author -> unknown".
- [x] New-task fallback unchanged: `tests/task_claim.bats` "task file new in this PR (absent on main, present on head, no claimed_by) -> new".
- [x] Fix in place: `_session/task_claim.sh` `_tc_task_is_closed` and its use in `_tc_pr_owner`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_session/task_claim.sh` | `_tc_task_is_closed`, `_tc_pr_owner` | the fix |
| `tests/task_claim.bats` | end of file, plus head-fallback tests | regression tests |

## Closed (2026-12-13)

- Shipped in PR #399: `_tc_task_is_closed` gates the head-branch fallback in `_tc_pr_owner`.
- Met: both new bats tests green (red before the fix); existing `new`/`owned` tests unchanged.
- Docs reviewed (`address-pr`, `ccxp`, `drive`, `eta` SKILL.md): verdict semantics unchanged, no edit needed.
- Quality probe: shellcheck 0 findings, no regression.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0 code-class (tests red without the fix, green with it)
- Verification (`ccxp-skills:verification-before-completion`): yes, evidence per done criterion
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR thread
