---
status: Design
estimation: 1
source: owner request, job #1096, 2026-12-13
type: bug
claimed_by: cc1-07446173:0df45b6c0298b42f
claimed_role: interactive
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
