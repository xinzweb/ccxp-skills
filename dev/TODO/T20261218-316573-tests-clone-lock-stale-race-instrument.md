---
status: In Progress
estimation: 1
source: CI run 50448121105 (tests workflow, bats shard 2/4), job 50
type: bug
description: clone_lock.bats stale-lock race failed once in CI with no captured evidence; make the test print what the two takers saw
related: T20261218-206403, T20261218-383160
claimed_by: cc1-9f320372:f851f7f978a4926b
claimed_role: interactive
claimed_session: 89c13ab7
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
