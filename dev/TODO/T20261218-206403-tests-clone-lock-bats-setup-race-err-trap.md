---
status: In Progress
estimation: 1
source: CI run 50445740863 (tests workflow, bats shard 2/4), job 48
description: clone_lock.bats setup backgrounds sleep under bats' inherited ERR trap, which reports a spurious not-ok after teardown kills it
type: bug
claimed_by: cc1-9f320372:c287fb960dee64de
claimed_role: interactive
claimed_session: 89c13ab7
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
- **Follow-up**: about 50 more `sleep N ... &` sites in 26 other `tests/*.bats` files share the pattern (filed separately).
