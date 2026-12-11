---
status: Done
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 2 of T20261211-307689
related: T20261211-307689, T20261211-135660
description: Ledger locking: lock all writes, job next, ref next under lock
claimed_by:
claimed_role:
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

- [x] Ledger bats in `tests/ledger.bats`: two scripted writers racing `job next` and `next add` lose nothing and issue unique numbers.

## Done criteria

- [x] Concurrent `job next` is collision-free: race case in `tests/ledger.bats` passes.
- [x] Persona prompt (`agent-pairing/assets/ccxp-agent.md`) uses `job next`.

## Closed (2026-12-11)

- Shipped in the PR for branch `t20261211-226150-ledger-locking` (see its merge commit).
- `ledger-update` now takes `<ledger>.lock` itself (bounded ~10s wait, stale lock broken after 60s, via `_session/lock.sh`), so every write (`start`, `finish`, `next`, `park`, `ref next`, threads, `context set`) is serialized; reads stay lock-free.
- New `ledger.sh job next` reserves the next number under the lock with a `(reserved)` running row that `start` fills in; persona (`agent-pairing/assets/ccxp-agent.md`) uses it. CLI otherwise unchanged.
- Evidence: `tests/ledger.bats` race (8 concurrent `job next` + `next add` + `ref next s`: unique numbers, no lost rows), stale/live lock case; `ledger.bats`, `ledger_threads.bats`, `lock.bats`, `hud_data.bats`, `agent_pairing*.bats` all pass.
- Quality regression: none (no TS touched).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs listed above
- Diagnosing bugs: no, did not get stuck
- Receiving code review: see PR review comment
