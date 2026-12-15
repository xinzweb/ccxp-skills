---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-184374 (full local bats run)
related: [T20261214-184374, T20261110-173302]
description: the refresh-env SIGKILL sweep test failed once under a parallel local run
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-235304: refresh-env SIGKILL sweep test fails under load

## Problem

- `tests/1password_env_setup.bats` test "refresh-env SIGKILLed mid-refresh: next run sweeps the stale leftovers" failed once on 2026-12-14.
  - The failing line was `! ls "$REPO"/.env.tmp.* "$REPO"/.env.err.*`: one file of each was left after the second run.
- The run had four bats files in parallel, with other sessions' suites on the same machine. Alone, the file passed 3 of 3.
- The test uses `PATH="$STUB_BIN"` only, so the `gh`/`git` shims are not involved. The cause is not investigated.

## Done

- The cause is known and the test passes repeatedly under a parallel run.
