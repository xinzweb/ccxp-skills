---
status: In Progress
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-235304 (found while investigating the flaky kill tests)
related: [T20261214-235304, T20261107-939110]
description: refresh-env runs kill 0 when a signal arrives before op has started
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-837433: refresh-env signals its whole process group when stopped before `op` starts

## Problem

- The signal trap runs `kill "${_RE_PID:-0}"` (`1password-env-setup/scripts/refresh-env.sh`, in `refresh-env`), and `_RE_PID` is empty until `re-run-op` has forked `op`.
- A TERM, INT or HUP in that window runs `kill 0`, which signals every process in the caller's process group (direnv, the user's script, a test runner).
- Verified 2026-12-14: with `shasum` stubbed to take 2 s and the run in its own process group, TERM to `refresh-env` also reached a bystander shell.
- Done: a signal at any point of the refresh ends only `refresh-env` and its own `op`, with a test that fails on the current code. The test must run `refresh-env` in its own process group (`perl -e 'setpgrp(0,0); exec @ARGV'`), so a regression cannot signal the test run.
