---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-235304 (found while investigating the flaky kill tests)
related: [T20261214-235304, T20261107-939110]
description: refresh-env runs kill 0 when a signal arrives before op has started
claimed_by:
claimed_role:
---

# T20261214-837433: refresh-env signals its whole process group when stopped before `op` starts

## Problem

- The signal trap runs `kill "${_RE_PID:-0}"` (`1password-env-setup/scripts/refresh-env.sh`, in `refresh-env`), and `_RE_PID` is empty until `re-run-op` has forked `op`.
- A TERM, INT or HUP in that window runs `kill 0`, which signals every process in the caller's process group (direnv, the user's script, a test runner).
- Verified 2026-12-14: with `shasum` stubbed to take 2 s and the run in its own process group, TERM to `refresh-env` also reached a bystander shell.
- Done: a signal at any point of the refresh ends only `refresh-env` and its own `op`, with a test that fails on the current code. The test must run `refresh-env` in its own process group (`perl -e 'setpgrp(0,0); exec @ARGV'`), so a regression cannot signal the test run.

## Closed (2026-12-14)

- Shipped in PR #449 (`f9c92a05`, `c871e3ec`); claim PR #450, filed in PR #447. Fixed together with T20261214-235304.
- Met: the trap stops only its own `op`, with SIGKILL and a wait, and signals nothing before `op` exists.
  - Tests: "refresh-env TERM before op ..." (three) and "refresh-env TERM ends op even when the TERM does not" in `tests/1password_env_setup.bats`.
- An installed `<repo>/refresh-env` copy keeps the old trap until the setup skill is re-run there.
- Quality regression (max_fn_lines,file_loc): the previous record covered a test file only, so the script's own size reads as growth; the change adds one 9-line function.
- Follow-up: T20261214-246580.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes — Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6 and 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the cause was clear from the code and reproduced directly
- Receiving code review (`superpowers:receiving-code-review`): no — the review findings were reproduced and fixed, none pushed back
