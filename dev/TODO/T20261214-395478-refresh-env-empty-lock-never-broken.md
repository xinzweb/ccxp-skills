---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-246580 (review of PR 455, a defect that predates it)
related: [T20261214-246580]
description: a refresh-env killed during the lock mkdir leaves a lock with no pid file that is never broken
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-395478: refresh-env can leave a lock that is never broken

## Problem

- A TERM, INT or HUP that arrives while `re-lock` runs `mkdir` kills `refresh-env` before it writes `lock/pid` (`1password-env-setup/scripts/refresh-env.sh`, `re-lock`); no trap is set yet.
- Stale-lock recovery only breaks a lock whose pid is non-empty, so every later run that needs a refresh exits 75 with "another refresh holds ..." until someone removes `.env.refresh.lock` by hand.
- Reproduced in the review of PR 455 with a `mkdir` stub that sends the TERM, on bash 3.2 and 5.3; the script before that PR does the same.
- Done: a test leaves a lock with no pid file that way, and the next run gets past it (for example by breaking such a lock once it is old enough) without breaking a lock another run is just creating.
