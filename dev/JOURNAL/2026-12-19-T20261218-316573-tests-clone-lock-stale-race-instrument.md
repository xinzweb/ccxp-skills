---
status: Done
estimation: 1
source: CI run 50448121105 (tests workflow, bats shard 2/4), job 50
type: bug
description: clone_lock.bats stale-lock race failed once in CI with no captured evidence; make the test print what the two takers saw
related: T20261218-206403, T20261218-383160
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-316573: tests workflow: clone_lock.bats stale-lock race failed once, cause unproven, add failure instrumentation

## Problem

- **Type**: bug
- **Evidence** (run 50448121105, job `bats (shard 2/4)`, commit 1024732f, step "Run bats shard"):
  - `not ok 230 two racing takers of a stale lock: exactly one wins`
  - `# (in test file tests/clone_lock.bats, line 130)` / `` `[ "$wins" -eq 1 ]' failed ``
  - No second `ok 230` line, so `wins` was genuinely not 1 (0 or 2), not the spurious ERR-trap duplicate of T20261218-206403.
- **Status: Unconfirmed.** The commit predates b1171374 (the `spawn_sleeper` fix of T20261218-206403, PRs 705-707), whose ERR-trap-subshell mechanism is the only known source of flakes in this file; the next main run is green.
- **Not reproduced** (all with 0 failures):
  - macOS, current code and 1024732f: 360 runs each of the one test, 6 parallel loops, load average about 11.
  - Linux (ubuntu 24.04, bats 1.10, 6 busy loops): 150 runs of the 1024732f test.
  - 1600 direct races of two takers (macOS) and 500 under `set -eE` on Linux with load.
- **Code reading** (`_session/clone-lock.sh`): the guard-directory protocol serialises takers; no interleaving found that yields 0 or 2 winners. `_cl_mtime` returns non-zero when the dir vanishes mid-call, which aborts a `set -e` caller (loser only, so it cannot change the count).
- **Plan (instrumentation, no retry, no loosened assertion, d220)**: when `wins` is not 1, the test prints both takers' output, the lock state and holder file, and `ps lstart` of the three pids, so the next occurrence proves the cause. Then fix at that cause.

## Closed (2026-12-19)

- Shipped: `tests/clone_lock.bats` `_dump_stale_race` prints both takers' output, the lock directory, the holder file, the state and each pid's `ps` start time to fd 3 whenever the stale-race test's `wins` is not 1.
- Verified by forcing a double win locally (both takers given one pid): the block appears in the bats output; the 20 tests of the file pass.
- Cause stays Unconfirmed. The next failure of this test carries the evidence; fix it at that cause then (d220: no retry, no loosened assertion).
- Quality probe: not run (a test-only diagnostic, no production code touched).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, diagnostic-only change; the dump was checked by forcing a failure
- Verification (`ccxp-skills:verification-before-completion`): yes, forced-failure run and full file run
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review (`superpowers:receiving-code-review`): no findings
