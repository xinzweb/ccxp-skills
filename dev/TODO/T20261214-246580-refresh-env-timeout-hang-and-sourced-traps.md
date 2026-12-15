---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-837433 (review of PR 449, defects that predate it)
related: [T20261214-837433, T20261107-939110]
description: refresh-env can hang past its op timeout, and a sourced run loses the caller's traps
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-246580: refresh-env timeout can hang, and a sourced run takes the caller's traps

## Problem

All three are from reading `1password-env-setup/scripts/refresh-env.sh` (review of PR 449); none is reproduced yet.

- The timeout path in `re-run-op` sends TERM and then waits, so an `op` that ignores or loses the TERM holds `refresh-env` past `REFRESH_ENV_OP_TIMEOUT`.
- `_RE_PID` stays set after `op` is reaped, so a late signal sends SIGKILL to a freed PID (it would take PID reuse within that short tail).
- When sourced, the signal trap's `exit 75` exits the caller's shell, and `trap - INT TERM HUP` clears the caller's own traps.
- Done: each is reproduced by a test and fixed, or ruled out with the reason.
