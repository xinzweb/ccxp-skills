---
status: In Progress
estimation: 1
source: self-check 2026-12-30
type: bug
description: "The task-to-issue mirror can close a person's issue or duplicate every issue"
claimed_by: cc1-9f320372:751ef710df512c8e
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-308644: The task-to-issue mirror can close a person's issue or duplicate every issue

## Problem

- Any issue that mentions a task id counts as its mirror, and a failed listing counts as an empty repository.
- `actions/sync-tasks/sync.py:74` (severe): The task-to-issue index takes ANY issue whose body or title mentions a task id as that task's mirror issue, and the newest one wins. When the task file moves (for example to JOURNAL), a person's issue that only mentions the id has its body overwritten with the pointer text, gets a comment and is closed as completed, while the real mirror issue stays open. No Project token is needed.
  - Proof: Stub gh with #57 (mentions id) listed before mirror #12: MOVE to JOURNAL edited, commented and closed #57 as completed; #12 untouched
- `actions/sync-tasks/sync.py:99` (medium): If listing issues fails (rate limit, transient error) the run continues with an empty index, so backfill creates a second issue for every TODO and PARKING task (and sync creates duplicates for added or renamed files), and the run still ends green.
  - Proof: Stub gh with issue list failing, MODE=backfill: 'proceeding with empty index', POSTed new issues for every TODO file, rc=0

## Wanted

- Only an issue carrying the mirror's own marker is edited or closed; a failed listing ends the run with an error and creates nothing.

## Test that is red today

- test_sync.py: a person's issue mentioning a task id is left untouched when the task moves to JOURNAL.
