---
status: In Progress
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Read-only planner plus the two transition.sh additions run needs
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-242009: customer-support run: run_plan.sh planner + transition.sh flags (sub-task 2 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- `customer-support/scripts/run_plan.sh`: read-only planner, label + task + PR + marker in, `NEXT=<step> REASON=...` out; also serves `run --plan`.
- `transition.sh triage --no-task-comment` (skip the tracking comment) and a hidden `<!-- cs-delivered -->` marker on `deliver`.
- BATS with fixtures (mocked gh, no real issue touched), including a premature-deliver timeline and the synxdb-support#21 regression.
- Done: bats green for the new files; existing customer-support bats unchanged.
