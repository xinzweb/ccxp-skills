---
status: In Progress
estimation: 2
source: T20261218-206403 follow-up (CI run 50445740863)
description: convert the remaining background sleep sites in tests/*.bats to spawn_sleeper so none can print a spurious not-ok
type: chore
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261218-383160: tests: move the remaining background sleep sites to spawn_sleeper

## Problem

- **Type**: chore
- T20261218-206403 found that `sleep N ... &` in a bats test leaves a subshell with bats' inherited ERR trap (`set -eET`); killing the sleep in teardown can print a spurious `not ok` (CI run 50445740863, `tests/clone_lock.bats`).
- That task added `spawn_sleeper` to `tests/test_helper.bash` and converted only `clone_lock.bats`.
- About 50 sites in 26 other files still use the bare form (`grep -rnE 'sleep [0-9]+[^|;]*&' tests`), for example `tests/bus_autoreg.bats:23`, `tests/bus_sessions.bats:24`, `tests/agent_pairing_job_slots.bats:33`.
- Convert each site that is killed or outlives its test; keep behaviour identical, and run the file's tests after each conversion.
