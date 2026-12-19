---
status: Done
estimation: 1
source: CI run 50458295505 (workflow tests), 2026-12-19; follows T20261218-206403
type: bug
tier: 1
related: T20261218-206403
description: tests workflow bats clone_lock.bats setup flake - spawn_sleeper subshell killed before exec runs bats EXIT trap
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261219-114269: tests workflow: clone_lock.bats setup spurious "not ok" (spawn_sleeper killed before exec)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: bug
- **Evidence** (run 50458295505, job `bats (shard 0/4)`, commit 4b66b79b, step "Run bats shard"):
  - `ok 402 sourcing is side-effect free`, then a second line `not ok 402 sourcing is side-effect free`
  - `# (from function 'spawn_sleeper' in file tests/test_helper.bash, line 333, from function 'setup' in test file tests/clone_lock.bats, line 14)` / `` `spawn_sleeper; HOLDER_B=$SPAWNED_PID' failed ``
  - Same test and line failed in run 50445740863; PR #706 (`exec sleep`) and #722 did not remove it.
- **Root cause (reproduced)**: two printers for one test. `spawn_sleeper` forks `( exec sleep ... ) &`; under bats `set -eET` the child inherits the EXIT trap (`bats_teardown_trap as-exit-trap`). Test 402 is trivial, so teardown's `kill` can reach the child before it has run `exec`. A bash subshell killed by SIGTERM runs the inherited EXIT trap, which prints `not ok` (BATS_TEST_COMPLETED is empty in the child) with the stack of the child (spawn_sleeper line 333).
- **Repro**: Ubuntu 24.04 container, 6 busy loops, 400 x `( exec sleep 30 ) & kill $!` under `set -eET` with an EXIT trap: the trap fired in a subshell once in 400.
- **Fix direction (d220, no retry/skip)**: `spawn_sleeper` returns only after the child has exec'd into `sleep` (poll `ps -o comm=`), so teardown can never signal a pre-exec bash child. Add a regression test for that postcondition.

## Closed (2026-12-19)

- Shipped in PR #725 (fix) after claim PR #724 and filing PR #723; evidence: CI run 50458295505 (`ok 402` then `not ok 402`, trace in `spawn_sleeper`).
- Root cause proven: the forked bash child still carried bats' EXIT trap until `exec`; a fast test's teardown SIGTERM in that window ran the trap in the child (reproduced 1 in 400 on Ubuntu under load).
- Fix: `spawn_sleeper` returns only once the child is `sleep`; new postcondition test in `tests/test_helper_fakes.bats`. Verified: 60 runs of `clone_lock.bats --jobs 4` under CPU load on Ubuntu 24.04, 0 failures; CI green on #725.
- Unverified: the next real CI runs (the flake was intermittent).
- Quality probe: not run (test-helper change only).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, test added with the fix, helper-level change
- Verification (`ccxp-skills:verification-before-completion`): yes, evidence gathered per criterion
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): yes, hypothesis-driven repro in a Linux container
- Receiving code review (`superpowers:receiving-code-review`): no findings to answer
