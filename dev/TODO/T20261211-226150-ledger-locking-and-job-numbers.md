---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 2 of T20261211-307689
related: T20261211-307689, T20261211-135660
description: Ledger locking: lock all writes, job next, ref next under lock
claimed_by: cc1-9f320372:4672b5fedf349c7d
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-226150: Ledger locking: lock all writes, job next, ref next under lock

## Problem

- **Type**: feature (sub-task 2 of T20261211-307689; design in that file)
- Close the lost-write and duplicate-number risk (umbrella section 3, Locking). This can ship before anything else.

## Scope

- Every ledger write goes through `ledger-with-lock "$(ledger-file).lock"` (helper at `hud/scripts/ledger.sh:605`); renders stay best-effort.
- New `ledger.sh job next` reserves the next job number under the lock and writes a placeholder; the persona uses it instead of reading `next_job` from `show`.
- `ref next` (n, s, k) gets the same lock.

## Test plan

- [ ] Ledger bats in `tests/ledger.bats`: two scripted writers racing `job next` and `next add` lose nothing and issue unique numbers.

## Done criteria

- [ ] Concurrent `job next` is collision-free: race case in `tests/ledger.bats` passes.
- [ ] Persona prompt (`agent-pairing/assets/ccxp-agent.md`) uses `job next`.
