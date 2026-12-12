---
status: In Progress
scheduled: 2026-12-07
estimation: 2
source: T20261124-444596 survey (epic E2)
description: drive claim-pr.sh: claim branch, release-others, acquire, status-preserve
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-156876: drive claim-pr.sh: claim branch, release-others, acquire, status-preserve

## Problem

- **Type**: chore
- Survey rank 2 (T20261124-444596). `drive/SKILL.md` Phase 1 Claim PR (branch, `release-others`, `acquire`, revert unrelated edits, commit) plus the status-preserve snippet duplicated in `address-pr/SKILL.md` §1.6 (`free`/`new`) and `ipm/SKILL.md` step 3.4. All deterministic; the one judgment (Design versus In Progress) is an argument.
- Risk: it writes task files; a live /drive uses the prose, so keep arguments of `task_claim.sh` untouched.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).
