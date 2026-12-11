---
status: In Progress
estimation: 2
depends_on: [T20261211-271843]
source: split of T20261123-424791 (HUD shows RCA progress per Slack failure alert)
related: T20261123-424791
description: HUD data helper reads the local alert-state file and exposes an rca field to the model
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-217400: HUD helper field for RCA progress

## Problem

- The band needs `rca: {done, total, unhandled, items[]}` from the state file of T20261211-271843, read locally (no Slack, no network on the render path).
- Done when:
  - `hud/scripts/hud-data.sh` emits an `rca` object (counts for the last 7 days, items with ts, run id, workflow, state, age); absent file means no field.
  - `hud/model.ts` parses it defensively (untrusted input, same style as `ci`, `hud/model.ts:195`).
  - `unhandled` counts alerts in state `reported|unhandled` older than a grace period (default 30 minutes, config key `rcaGraceMinutes`).

## Test plan

- [ ] Bats for the helper with a temp alerts dir; `claude plugin test hud` model tests for parsing: empty, malformed, each state.
