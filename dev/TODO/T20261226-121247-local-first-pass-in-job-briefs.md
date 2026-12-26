---
status: In Progress
estimation: 1
source: owner request, 2026-12-26
description: Every job brief tells the job to try the local model first for long output, file search and picture checks
type: feature
related: T20261224-145829
claimed_by: cc1-9f320372:7bf07028ca1c13f5
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261226-121247: First pass local inside every job brief

## Problem

- **Type**: feature (point 4 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- Tool output read by Claude jobs over 3 days to 2026-12-26: about 10.4M tokens from shell commands and 2.1M from file reads; the main session added 1.5M from shell commands and 356 pictures.
- The reading-list scout (T20261224-145829) covers the start of a job only.

## Design

- The job-brief builder adds a short standing part: long command output, file search and picture checks go to the local lane first.
- Each call has a script check of the answer; only a failed or unclear answer goes to Claude.
- The part is left out when the lane is not set up; on by default, one off switch.

## Acceptance

- A bats test: the brief holds the part with the lane set up, and not without it or with the switch off.
- One command does "run, keep the full output in a file, ask the local model, check", and fails open to the file.
