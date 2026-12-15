---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-184374 (full local bats run)
related: [T20261214-184374, T20261110-173302]
description: the refresh-env SIGKILL sweep test failed once under a parallel local run
claimed_by:
claimed_role:
---

# T20261214-235304: refresh-env SIGKILL sweep test fails under load

## TLDR

- **Type**: bug
- **Problem**: the test kills `refresh-env` before its `op` stub is running, so the orphaned `op` later runs the replacement stub and writes new temp files.
- **Solution**: signal only once `op` itself is running, end that orphan before replacing the stub, and assert that neither kind of temp file is left.

## Problem

- `tests/1password_env_setup.bats` test "refresh-env SIGKILLed mid-refresh: next run sweeps the stale leftovers" failed once on 2026-12-14.
  - The failing line was `! ls "$REPO"/.env.tmp.* "$REPO"/.env.err.*`: one file of each was left after the second run.
- Reproduced 2026-12-14 with a harness that runs the test's steps 24 at a time.
  - With the test's replacement stub, 9 of 192 runs left files: 7 left both (the reported failure), 2 the `.tmp` only, which the assertion does not catch.
  - A left `.env.tmp.*` held `materialized`, stamped after the test's `touch`. Only the replacement stub writes that word.
- Impact: a red run that looks like a product defect, and an assertion that hides most leftovers.

## Context

- The test starts `refresh-env` with an `op` stub that sleeps, sends SIGKILL, swaps in a working stub and runs `refresh-env` again.
- SIGKILL ends the `refresh-env` shell only. Its forked `op` child lives on.
- Load stretches the start of that child: `env`, then `bash`, then reading the stub file.
- The run that failed had four bats files in parallel, with other sessions' suites on the same machine.

## Root cause

- The test takes "`.env.err.*` exists" as "the refresh is under way". `re-do-refresh` creates that file with `mktemp` (`1password-env-setup/scripts/refresh-env.sh`) before it hashes the template and forks `op` in `re-run-op`.
- The kill therefore often lands while the orphan is still starting. It then reads the stub file after the test replaced it, and:
  - runs `echo "op $*" >>"$OP_CALLS"`, but the first run was started without `OP_CALLS`, so bash writes an error into the old `.env.err.*` (its stderr) and its mtime is fresh again;
  - writes `materialized` to the old `-o` path, a fresh `.env.tmp.*`.
  - Before the sweep this leaves both files; after it, only the `.tmp`. Found by the PR 447 review, then verified with the harness.
- The race dates to `bd3ed583` (2026-11-10, T20261110-173302): a lock-directory wait plus `sleep 0.3`. `7bb8c537` the same day replaced it with the `.env.err.*` wait and removed that margin. Both were timing guesses: an oversight, not a decision.
- The weak assertion: `! ls A B` succeeds when either file is missing. It came with `b212a4d2` and `bd3ed583`.
- Not a product defect: a killed run cannot trap SIGKILL, and a later run sweeps what an orphaned `op` writes once it is old enough.

## Solution

- In the test file only, add a helper that starts a hanging refresh and returns once the `op` stub has written its own PID.
  - The wait is bounded (30 s) and asserted.
  - The background run closes fd 3, so a leftover child cannot hold bats open.
- The SIGKILL test then ends the orphaned `op` by that PID, and waits for it to exit, before it replaces the stub.
- The SIGTERM test ("refresh-env killed mid-refresh removes temp files and the lock") uses the same helper in place of `sleep 0.3`.
- Replace the four `! ls "$REPO"/.env.tmp.* "$REPO"/.env.err.*` lines with a helper that fails when either kind is left.
- Rejected:
  - a longer `sleep` before the kill: still a timing guess, and slower;
  - a retry or a skip: the owner's rule is to fix a flaky test at its cause;
  - an `lsof`-based sweep change in the script: the script behaves as designed here.
- Separate product bug found on the way, filed as T20261214-837433: a signal before `op` is forked makes the trap run `kill 0`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `tests/1password_env_setup.bats` | 586-624 | the two kill tests |
| `tests/1password_env_setup.bats` | 481, 606 | other uses of the weak assertion |
| `1password-env-setup/scripts/refresh-env.sh` | `re-run-op`, `re-do-refresh`, `re-sweep-stale` | cited, not changed |

## Test plan

- [x] With the `op` stub's start slowed by 1 s (scratch copy), the old test leaves `.env.tmp.*` and the new one does not.
- [x] `bats tests/1password_env_setup.bats` passes.
- [x] Both kill tests pass repeatedly with many copies of the file running in parallel.
- [x] No `op` stub or `refresh-env` process is left after the run.

## Done criteria

- [x] Cause known and recorded: §Root cause above.
- [x] The two kill tests signal only once `op` runs: `tests/1password_env_setup.bats` helper `_start_hanging_refresh`.
- [x] A single leftover of either kind fails: `tests/1password_env_setup.bats` helper `_no_temp_files`.
- [x] The test passes repeatedly under a parallel run: the parallel bats runs in the test plan.

## Closed (2026-12-14)

- Shipped in PR #449 (`b14c455b` test fix, `f9c92a05` and `c871e3ec` script fix); claim PR #446, design PR #447.
- Met: the old test fails with `op` startup slowed by 1 s and the new one passes; the file is 55 of 55 on merged `main`; CI green on all four bats shards.
- Parallel runs: the whole file 24 times (8 at a time) and the kill tests 240 times each (24 at a time) on the test-only fix; on the final head, the six signal tests 24 times each (4 at a time). No failures.
  - The unchanged kill tests also passed 240 bats runs, so bats load alone does not show the fault; the harness and the delayed start do.
- Scope grew in review: the SIGTERM test could still hit a script bug, fixed here as T20261214-837433 (claim PR #450).
- Load incident: a review agent of this run started 40 busy loops (`timeout 150`, not niced) and the owner saw the Mac at 100% CPU. All exited.
  - For race reproduction, inject a delay or an ignored signal; do not generate CPU load.
- Quality regression (design_score): 88 against the previous record; still above the 70 gate, the missing points are the sections written at close.
- Follow-up: T20261214-246580 (defects in the script that predate this work).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes — Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6, its post-merge checklist at 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the cause was found during design
- Receiving code review (`superpowers:receiving-code-review`): no — the review findings were reproduced and fixed, none pushed back
