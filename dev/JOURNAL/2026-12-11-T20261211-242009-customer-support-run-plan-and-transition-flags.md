---
status: Done
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Read-only planner plus the two transition.sh additions run needs
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-242009: customer-support run: run_plan.sh planner + transition.sh flags (sub-task 2 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- `customer-support/scripts/run_plan.sh`: read-only planner, label + task + PR + marker in, `NEXT=<step> REASON=...` out; also serves `run --plan`.
- `transition.sh triage --no-task-comment` (skip the tracking comment) and a hidden `<!-- cs-delivered -->` marker on `deliver`.
- BATS with fixtures (mocked gh, no real issue touched), including a premature-deliver timeline and the synxdb-support#21 regression.
- Done: bats green for the new files; existing customer-support bats unchanged.

## Closed (2026-12-11)

- Shipped in PR #117: `customer-support/scripts/run_plan.sh`, `transition.sh triage --no-task-comment`, `deliver` writes the `cs-delivered` marker; SKILL.md notes both.
- Met: bats green for the new files (`tests/customer_support_run_plan.bats`, `tests/customer_support_transition_run.bats`); the 10 existing customer-support bats files are unchanged and green (172 tests together).
- Premature-deliver timeline (the synxdb-support#21 shape) is reproduced from a flag fixture; no live issue was read or touched.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): new code only (info-level source-follow notes, two new test files and one new script); `cs-transition` grew by one branch of the existing dispatcher function.
- Follow-ups: none filed; remaining sub-tasks T20261211-367967, T20261211-136729, T20261211-272094 are already tracked.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, not invoked as a separate skill; tests written alongside code
- Verification (`superpowers:verification-before-completion`): bats and shellcheck run before PR
- Systematic debugging: no, did not get stuck
- Receiving code review: see PR #117
