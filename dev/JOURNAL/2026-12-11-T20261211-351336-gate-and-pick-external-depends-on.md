---
status: Done
estimation: 2
depends_on: [T20261211-215356]
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Gate step: auto-pick and autopilot treat an open external condition in depends_on as the gate, via the shared reader
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-351336: todo-gated, leaf and autopilot pick read external depends_on entries

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." Do not reintroduce a category split in the schema.
- Scope: `todo-gated` in `todo/scripts/_lib.sh`, `todo-next.sh --skip-gated`, `todo-deps.sh leaf`/`chain` (external entries appear as non-task nodes, never as files), `autopilot/scripts/autopilot-state.sh` `top`/`pickable` (and a way for the dispatcher to name a task whose only open dependency is an external condition, so /drive can chase it).
- Done when: tests in `tests/todo-next.bats`, `tests/todo-deps.bats`, `tests/autopilot_state.bats` show the same gating from depends_on as from legacy needs, and a mixed task (task ids plus external entries) still resolves its first open leaf.
- Constraint: the todo, autopilot and HUD scripts run live; keep existing commands working and keep reading old `needs:` lines until the migrate pass has run. Tests use temp dirs only.

## Closed (2026-12-11)

- Shipped in the PR of branch `t20261211-351336-gate-external-depends-on`: `todo-gated` (`todo/scripts/_lib.sh`) now reads `todo-external`, so an external `depends_on` entry gates auto-pick, `todo-deps.sh leaf` and `autopilot-state.sh eligible` exactly like a legacy `needs:` line (still read until migrated).
- New `todo-deps.sh external [T<id>]` names the gated tasks and their conditions for the chase sub-task (T20261211-203504).
- Tests: `tests/todo-next.bats`, `tests/todo-deps.bats`, `tests/autopilot_state.bats` (mixed task still resolves its first open leaf).
- Quality probe: not run (unattended docs/shell change, record-only).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside
- Verification (`ccxp-skills:verification-before-completion`): yes — bats files above run green
- Diagnosing bugs: no
- Receiving code review: no
