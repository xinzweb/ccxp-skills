---
status: Done
estimation: 2
source: T20261218-206403 follow-up (CI run 50445740863)
description: convert the remaining background sleep sites in tests/*.bats to spawn_sleeper so none can print a spurious not-ok
type: chore
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-383160: tests: move the remaining background sleep sites to spawn_sleeper

## Problem

- **Type**: chore
- T20261218-206403 found that `sleep N ... &` in a bats test leaves a subshell with bats' inherited ERR trap (`set -eET`); killing the sleep in teardown can print a spurious `not ok` (CI run 50445740863, `tests/clone_lock.bats`).
- That task added `spawn_sleeper` to `tests/test_helper.bash` and converted only `clone_lock.bats`.
- About 50 sites in 26 other files still use the bare form (`grep -rnE 'sleep [0-9]+[^|;]*&' tests`), for example `tests/bus_autoreg.bats:23`, `tests/bus_sessions.bats:24`, `tests/agent_pairing_job_slots.bats:33`.
- Convert each site that is killed or outlives its test; keep behaviour identical, and run the file's tests after each conversion.

## Closed (2026-12-19)

- Shipped in the PR carrying this file: 45 bare `sleep N &` sites in 25 `tests/*.bats` files now use `spawn_sleeper` (`SPAWNED_PID`).
- Left as is: `tests/repos_worktrees.bats:79` (already `exec sleep` in a subshell, no shell remains) and the `1password_env_setup.bats` sites (inside generated scripts run outside bats).
- Verified: the 25 touched files ran green, 737 tests, no `not ok`.
- Quality probe: shellcheck 0 findings; other scanners not installed. No regression.
- Doc-impact flag on `ccxp/SKILL.md` ("reclaim_sweep.bats") reviewed, no change needed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, behaviour-preserving test refactor, the touched tests are the verification
- Verification (`ccxp-skills:verification-before-completion`): yes, test run evidence above
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review
