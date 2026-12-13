---
status: In Progress
estimation: 1
source: dispatcher job #7, 2026-12-13 (PR #394 / T20261213-344543)
related: T20261213-175629
type: bug
description: /address-pr ownership gate returns owned:<dead claimant> from a stale claimed_by on the PR head branch when the task was closed on main
claimed_by: cc1-9f320372:5a4f9b9280811e7c
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261213-112469: pr-owner reads a stale claim from the PR branch when the task is closed on main

## Problem

- **Type**: bug
- **Symptom**: `/address-pr`'s entry gate (`address-pr/scripts/entry-gate.sh`) refused to merge PR #394 with `owned:cc1-9f320372:4429f72e33ced9ef`.
  - That claimant is a finished job's removed worktree, so the claim is dead.
  - Task T20261213-344543 was claimed at branch time, then closed and journaled on `main` with `claimed_by` cleared; the PR branch still carried the old claim.
- **Workaround used**: rebase the PR branch onto `origin/main`; the gate then read `untracked`.
- **Likely cause** (`_session/task_claim.sh`, `_tc_pr_owner`, ~line 1042):
  - The task file is no longer under `dev/TODO/` on `main` (moved to `dev/JOURNAL/`), so `_tc_resolve_task_location` fails.
  - The same-repo fallback `_tc_resolve_task_location_head` then finds the stale TODO copy on the PR head branch and reads its `claimed_by` (`via_head=1`).
  - The closed-on-main checks (`_tc_pr_is_journal_amendment`, `_tc_pr_own_on_closed_task`, T20261213-175629) only run when the head lookup also fails, so they never get a chance here.
- **Expected**: task state (location TODO vs JOURNAL, status, `claimed_by`) is read from `origin/main`, not the branch copy.
  - If the task is journaled on `main`, the verdict is `untracked` (or the closed-task path) regardless of the branch's stale file.
  - Alternative: treat a branch copy that differs from `main` as stale.
  - The head-branch fallback stays only for tasks genuinely absent from `main` (the `new` case, T20260918-404944).
- **Done when**: the repro below is a passing bats test and PR #394-style PRs merge without a rebase.

## Repro idea (bats, synthetic repo)

- Extend `tests/task_claim.bats` (stub the I/O seams as the existing `pr-owner:` tests do around line 715), or build a local bare "origin" repo:
  - On `main`: `dev/JOURNAL/2026-12-13-T<id>-slug.md` exists, no `dev/TODO/T<id>-*.md`.
  - On branch `t<id>-slug`: `dev/TODO/T<id>-slug.md` with `claimed_by: cc1-deadbeef:0123456789abcdef`.
  - PR title or body links `T<id>`; PR author is the current gh user.
- Assert `_tc_pr_owner <pr>` prints `untracked`, not `owned:cc1-deadbeef:0123456789abcdef`.
- Regression guards:
  - Task absent from both `main` TODO and JOURNAL, present only on the head branch, unclaimed: still `new`.
  - Task live in `main` TODO claimed by another session: still `owned:<by>`.
