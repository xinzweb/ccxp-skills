---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "The task-to-issue mirror can close a person's issue or duplicate every issue"
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-30)

Both findings were reproduced with stubs and are mended in `actions/sync-tasks/sync.py`.

- Only the mirror's own issues are indexed, so only they are edited, commented or closed. The title is not
  read; a task ID somewhere in a body is not enough.
- A listing that fails, is not a list, or reaches the cap (raised from 1000 to 10000) ends the run with
  exit 1 before anything is created.

How mirror issues that exist already are recognised: the body's first line is the generated
`**Task file**:` permalink to a file under `dev/TODO`, `dev/PARKING` or `dev/JOURNAL`, and the body holds
the sentence "This Issue is a thin pointer to the task file (canonical source)." The template had not
changed since the first public release; the owner part of the link is not compared, so a renamed or
moved repository keeps its mirrors. The next body update appends `<!-- task-mirror:T... -->`. An issue
whose generated sentence a person removed, before it got the marker, is no longer a mirror: the task then
gets a second issue, and nothing of the person's is touched.

Behaviour changes against 10.14.0:

- An issue opened by hand with a task ID in its title is no longer adopted as that task's mirror.
- Of several mirrors for one task, the marked, then the oldest, is used (before: the newest).
- A failed listing fails the workflow run.

No issue of this repository or any other was touched.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate skill run - the new tests in `test_sync.py` seen failing first
- Verification (`/check done`): no separate skill run - the tests and the merge gate
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no - the review finding was reproduced by a test first
