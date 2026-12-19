---
status: Done
estimation: 1
source: CI run 50445740863 (tests workflow, bats shard 2/4), job 48
description: clone_lock.bats setup backgrounds sleep under bats' inherited ERR trap, which reports a spurious not-ok after teardown kills it
type: bug
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-206403: tests workflow: clone_lock.bats setup race (ERR trap inherited by backgrounded sleep)

## Problem

- **Type**: bug
- **Evidence** (run 50445740863, job `bats (shard 2/4)`, commit 3ee8e1d4, step "Run bats shard"):
  - `not ok 267 sourcing is side-effect free` then `ok 267 sourcing is side-effect free`
  - `# (from function 'setup' in test file tests/clone_lock.bats, line 14)` / `` `sleep 300 3>&- >/dev/null 2>&1 & HOLDER_B=$!' failed ``
  - The commit only touched `agent-pairing/scripts/verify-delivery.sh`, which this test never loads.
- **Root cause (reproduced)**: bats runs tests under `set -eET`, so the ERR trap is inherited by the subshell forked for `sleep ... &`. That subshell stays resident; when teardown kills the sleep (rc 143) the child's ERR trap fires and writes a second, failing TAP result for the already-finished test. Reproduced 1 in 60 runs of `bats --jobs 4 tests/clone_lock.bats` with 6 busy loops on the host; 0 in 40 idle runs.
- **Fix**: spawn holders as `( exec sleep N ... ) &` via a shared `tests/test_helper.bash` helper, so no shell (and no trap) remains. The fix lands in a separate PR for `tests/clone_lock.bats`.
- **Follow-up**: about 50 more `sleep N ... &` sites in 26 other `tests/*.bats` files share the pattern (T20261218-383160).

## Closed (2026-12-18)

- Fixed in PR 706: `spawn_sleeper` helper (`( exec sleep )`) in `tests/test_helper.bash`, used by `tests/clone_lock.bats`.
- Verification: 1 in 60 reproduced under CPU load before; 0 in 40 after; all 4 bats shards green on the PR.
- Follow-up: T20261218-383160 (the same `sleep N ... &` pattern in other test files).

## Skills invoked

- `/task new`, `/task top`, `/address-pr`
