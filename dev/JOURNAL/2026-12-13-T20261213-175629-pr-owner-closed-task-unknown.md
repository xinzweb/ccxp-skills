---
status: Done
estimation: 1
source: owner request, job #1096, 2026-12-13
type: bug
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-175629: pr-owner returns unknown for own PR whose task is already journaled

## Problem

- **Type**: bug
- `task_claim.sh pr-owner` (`_tc_pr_owner`, `_session/task_claim.sh`) returns `unknown` when the PR's linked task file is in `dev/JOURNAL` and the PR changes more than journal files; `address-pr/scripts/entry-gate.sh` then exits 22 and `/address-pr` stops.
- Seen on PR #358 (persona edit, links closed task T20261212-197892): `entry-gate.sh` exit 22, `pr-owner 358` unknown.
- Existing tests pin the old behavior ("code PR on a closed task -> still unknown", `tests/task_claim.bats`); only a docs-only journal amendment (T20261207-165038) resolves today.
- Done looks like:
  - closed task + PR author is the current gh user -> `untracked` (nothing left to claim, proceed)
  - fail-closed kept for: other author, unreadable author or login, API failures, task not in the journal, capped file list
  - bats tests in `tests/task_claim.bats` and entry-gate coverage (temp `CLAUDE_CONFIG_DIR`); `address-pr/SKILL.md` gate line updated

## Solution

- Design approved in-conversation 2026-12-13 (owner request, job #1096).
- `_tc_pr_own_on_closed_task` (`_session/task_claim.sh`): task file in the journal on `main` AND PR author equals the current gh user -> `untracked`; called after the journal-amendment check in `_tc_pr_owner`.
- Fail closed (unknown): other author, unreadable login/author, API failure, task not in the journal.

## Done criteria

- Own code PR on a closed task -> untracked: `tests/task_claim.bats` "author is the current user -> untracked (PR 358 shape)"
- Other author, task not journaled, login unreadable -> unknown: the three sibling tests in the same section
- SKILL.md gate line updated: `address-pr/SKILL.md` §1 `0` bullet

## Closed (2026-12-13)

- Shipped in the PR that carries this file (claim PR #376, filing PR #375); full `tests/task_claim.bats` (159) and `tests/address_pr_entry_gate.bats` pass.
- Follow-up: none. Design-score gate skipped (design approved in conversation).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (tests written with the change)
- Verification (`ccxp-skills:verification-before-completion`): yes, tests run fresh
- Diagnosing bugs: no
- Receiving code review: no
