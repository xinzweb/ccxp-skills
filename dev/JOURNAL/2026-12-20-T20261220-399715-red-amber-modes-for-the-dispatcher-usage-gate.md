---
status: Done
estimation: 1
source: owner decisions d100000201 (RED) and d100000202 (AMBER), relayed 2026-12-20; "go all"
related: T20261220-268959
description: RED = DOP 0 with no override; AMBER = 1 job at a time plus an owner-set DOP cap the gate honours
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-399715: RED and AMBER modes for the dispatcher's usage gate

## Problem

- **Type**: feature
- Today the gate (`agent-pairing/scripts/dop-gate.sh`, `usage-mode.sh`) allows AMBER 2 jobs at a time and RED 1.
- Owner decision d100000201 (RED):
  - DOP 0 for every dispatch: autopilot cycles, routines and CI-failure jobs included; no override.
  - The dispatcher (coordinator) stays online.
  - Running jobs are asked by default to push their work and stop at a safe point.
  - Queued jobs wait until the mode leaves RED.
- Owner decision d100000202 (AMBER):
  - 1 job at a time, plus an owner-set DOP cap that the gate honours.
  - AMBER already shows whenever a usage window runs out before its reset (PR #778, d100000200).
- Builds on the ledger job queue (T20261220-268959, merged): refused jobs are held by `ledger.sh queue add`, popped when the gate has a slot.

## Design

- `usage-mode.sh` owns the mode to DOP table (GREEN unlimited, AMBER 1, RED 0); `dop-gate.sh` sources it (DRY).
- Owner cap: `dop-gate.sh cap [show | set <n> | clear]`, one number kept beside the usage-mode state file; effective limit = min(mode limit, cap); RED stays 0 whatever the cap.
- Gate messages: `RED: no new jobs, queued` and `AMBER: 1 job at a time, queued` (the cap case says `DOP cap <n>: queued`).
- RED check ignores the running count (limit 0) and the autopilot-row exemption, so it covers the hook, `job-launch.sh`, the verifier gate and the autopilot.
- Persona: on entering RED, ask every running job (SendMessage) to push its work and stop at a safe point; never `queue pop` while the gate refuses.
- Autopilot Phase 2 runs `dop-gate.sh check` before any dispatch, urgent included.
- MINOR: old invocations keep working; limits only get stricter.

## Done when

- `tests/dop_gate.bats` and `tests/usage_mode.bats` cover RED 0 (any running count), AMBER 1, the cap, fail-open.
- README, `model-picking.md`, persona and autopilot docs state the new limits.

## Closed (2026-12-20)

- Shipped in the PR that carries this file (see its description); no release, version bump or tag (10.1.0 is cut separately).
- Met: RED DOP 0 with no override (`dop-gate.sh`, `tests/dop_gate.bats`); AMBER 1 job (`um-dop-of`, `tests/usage_mode.bats`); owner cap `dop-gate.sh cap`; HUD and docs wording; persona rule for running jobs; autopilot Phase 2 gate.
- Reading of d100000202: the cap lowers GREEN and can never raise AMBER (1) or RED (0).
- Not changed: the autopilot's own `max_dop`; routines and CI-failure jobs are covered through the numbered-dispatch hook and `job-launch.sh`.
- MINOR: limits only get stricter, nothing removed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - tests updated alongside the change
- Verification (`/check done`): yes - full `bats tests/` run before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no - did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
