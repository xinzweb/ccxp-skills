---
status: Done
estimation: 1
source: owner request in a session, 2026-12-26
description: A batch keeps its good part; honest LOCAL share; one pair of marks in the HUD; one memory gate
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-246737: Local batches keep their good part, an honest LOCAL share, one pair of HUD marks, one memory gate

## Problem

- **Type**: feature
- A `batch` with one failed piece, or one quote that is not in the text, is `failed` as a whole (exit 7, card `redone`), and three such cards switch the kind off
  - measured on four runs: three were useful, all three were `redone`
  - a reader's `good` does not replace the automatic `redone`, so the kind stays off
- The HUD's LOCAL share counts failed local jobs as local work, and Claude jobs that were only queued as jobs that ran
- The HUD mixes several ticks and crosses; the owner wants one pair: a tick drawn green, a cross drawn red, no boxed emoji
- Memory is checked for the lane's own jobs only; a heavy program started outside it drove the machine into swap
- **Done**: the good items of a batch are its result, the share counts jobs done and started, one pair of marks everywhere in the HUD, one command every heavy local program asks first

## Closed (2026-12-26)

- Batch: PR 895. Good items are the result, the others go to a list beside it; exit 0 as `partial` from 9 of 10 pieces and items; `--only` asks missing pieces again; a reader's verdict replaces the automatic card.
- Why a piece failed: the two failed requests ended in seconds with HTTP 200, so the reply was unreadable, neither too long nor too slow. Such a piece is now asked once as two halves.
- HUD: PR 896. One tick drawn green and one cross drawn red; the LOCAL share counts local jobs done and Claude jobs started.
- Memory gate: PR 897. `local-job.py room <GB>`; `local-lane.md` and `standing-rules.md` say to ask it.
- Open: a lane job keeps its own memory check and does not look for other heavy programs.
- After the merge the kind is switched on again with `local-job.py reset batch` on the machine where it switched off.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no skill call; tests were seen failing first for the batch, queued-job and memory gate changes, the mark tests were not run before the change
- Verification (`/check done`): `/pr address` gates
- Diagnosing bugs (`/diagnose`): no
- Receiving code review: the review comments on the three PRs
