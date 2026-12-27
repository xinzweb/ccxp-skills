---
status: In Progress
estimation: 1
source: owner request in a session, 2026-12-26
description: A batch keeps its good part; honest LOCAL share; one pair of marks in the HUD; one memory gate
type: feature
claimed_by: cc1-9f320372:418dd432ddc0efe6
claimed_role: interactive
claimed_session: 6dc8b215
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
