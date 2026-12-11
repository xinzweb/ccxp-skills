---
status: In Progress
estimation: 2
depends_on: [T20261211-242009, T20261211-367967, T20261211-136729]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Orchestration prose, one SKILL.md row, evals and gate-bypass regression tests
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-272094: customer-support run: run.md, SKILL.md row, evals, bypass tests (sub-task 5 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- `customer-support/run.md` (orchestration prose), one table row and `argument-hint` update in `SKILL.md`, evals (`tool_not_called` accept/close, `command_not_ran` `gh issue close`).
- Bypass regression tests: no `run` path reaches a label write outside `transition.sh`; `accept` unreachable; no `--force` delivery (synxdb-support#21).
- Done: bats and skill-score ratchet green. The dry-run on a test issue and the first real run stay with T20261020-131330 (owner-gated).
