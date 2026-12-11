---
status: Done
estimation: 1
source: Job 1342 (n362): five PRs in a row needed bats reruns on 2026-11-20
description: Two lock tests fail intermittently on the CI runner (ledger decision adds, autopilot state lock)
type: bug
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261120-160823: Flaky lock bats tests on CI (ledger concurrent adds, autopilot state lock)

## TLDR

- **Type**: bug
- **Problem**: lock-dependent bats tests flake on loaded CI runners (ledger concurrent adds, autopilot state lock, and bus multi-writer)
- **Solution**: `lock_acquire` waits to a wall-clock deadline scaled by `CCXP_LOCK_WAIT_SCALE` (CI sets 6); the bus test drains to completion instead of once
- Design approved in-conversation 2026-12-11 (autopilot cycle); no design PR, claim PR #145 landed first

## Problem

- **Type**: bug
- `tests/ledger.bats` "decision: concurrent adds are serialized ..." (8 parallel `ledger.sh decision add`) and the autopilot "state lock: a stale lock directory is broken; two writers both land" test fail intermittently on the GitHub runner and pass on macOS (looped 3 of 3 locally, also under CPU load).
- Evidence: PR runs 44777791430, and the `tests` runs of #671, #673, #674, #676, #677, #681 each failed one of the two at least once and passed on rerun; main's own run for the same content passed once.
- Suspected cause: the mkdir lock in `hud/scripts/ledger.sh` `ledger-with-lock` waits at most ~10 s (100 x 0.1 s) while each critical section runs several jq processes, so on a slow runner the 8th writer times out and its entry is lost; unverified.
- Done looks like: root cause found, the test or lock wait fixed so the suite no longer needs reruns, and the CI log of a failing run kept as evidence.

## Context

- The mkdir lock race (uutils mkdir not exclusive) was already fixed by T20261120-258991 (`_session/lock.sh`, commits 3ce9fe9, a81cb87); that is not the remaining cause.
- CI now runs `bats --jobs 4` inside each shard (`.github/scripts/run-bats.sh`), so parallel load is higher than when this task was filed.
- Evidence (this repo's CI): run 48799217232 (https://github.com/xinzweb/ccxp-skills/actions/runs/48799217232) and run 48784733926 (https://github.com/xinzweb/ccxp-skills/actions/runs/48784733926), both shard 3/4: `tests/bus.bats` "4 writers x many notes ..." failed at `wc -l ids = 4*N` (inbox had all lines, the drain delivered fewer).
- The ledger and autopilot failures cited above are from the old upstream repo and have no run here; reproduced locally instead: 6 `yes` CPU burners plus `bats --jobs 4` (the bus test failed under that load before the fix).

## Root cause

- Two causes, both load-dependent (verified for the bus test, assumed for the other two):
  - `lock_acquire` (`_session/lock.sh`) was a fixed count of tries (ledger 100 x 0.1 s, autopilot 200 x 0.05 s, stale age 5 s autopilot) with no way to widen it, so a runner whose critical sections (several jq calls each) run slow loses the 8th writer's entry.
  - `tests/bus.bats` "4 writers" did one final `drain`, but `deliver` caps a pass at `BUS_MAX_NOTES=500`, so a starved reader left a backlog and the note count came up short (verified: failed under load, passes after draining to a fixed point).

## Solution

- `lock_acquire`: bound the wait by a wall-clock deadline (`tries x pause`, rounded up) and scale both the deadline and the stale age by `CCXP_LOCK_WAIT_SCALE` (positive integer, default 1).
- `run-bats.sh`: on `CI=true` export `CCXP_LOCK_WAIT_SCALE=6` (unless set), so every lock-using test inherits the wider budget; production defaults are unchanged.
- `tests/bus.bats`: after writers end, drain until a pass adds no ids.
- Rejected: just raising tries in each caller (the PR #101-#107 approach; no shared knob, the next flake needs another bump); a lock that never times out (hides a dead holder, breaks the bounded-wait contract callers rely on).

## Test plan

- [x] `tests/lock.bats` (new): deadline, release-while-waiting, scale, stale-age scale, bad scale value
- [x] `tests/bus.bats`, `tests/ledger.bats`, `tests/autopilot_state.bats`, `tests/claimant_cache.bats` repeatedly under CPU load (`CI=true run-bats.sh`)
- [x] CI green on the PR, all required checks (PR #146)

## Done criteria

- [x] Deterministic wait budget configurable by env: `_session/lock.sh` `lock_acquire`, `tests/lock.bats`
- [x] Raised on CI without changing production defaults: `.github/scripts/run-bats.sh`
- [x] Bus multi-writer test no longer depends on a single final drain: `tests/bus.bats` "4 writers x many notes"
- [x] Failing-run evidence kept: the two run URLs in Context

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_session/lock.sh` | `lock_acquire` | wait deadline and scale |
| `.github/scripts/run-bats.sh` | `run-bats` | CI scale export |
| `tests/lock.bats` | all | new tests |
| `tests/bus.bats` | "4 writers" test | drain to fixed point |

## Closed (2026-12-11)

- Shipped in **PR #146**. Failing-run evidence: https://github.com/xinzweb/ccxp-skills/actions/runs/48799217232, https://github.com/xinzweb/ccxp-skills/actions/runs/48784733926 (bus multi-writer; the ledger and autopilot runs were upstream-only, reproduced locally under CPU load instead).
- Met: all Done criteria above.
- Unverified: whether the ledger/autopilot flakes recur; the wider budget is the fix for the lock-wait class, the bus drain is the fix for the bus test. Revisit if a lock test flakes on CI after this.
- Quality probe: skipped (autopilot cycle, no scoreboard entry).
- No follow-up tasks filed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - lock.bats written with the change, bus flake reproduced under load first
- Verification (`ccxp-skills:verification-before-completion`): yes - load runs plus CI evidence
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): yes - bus drain backlog hypothesis tested under load
- Receiving code review: no - clean bill
