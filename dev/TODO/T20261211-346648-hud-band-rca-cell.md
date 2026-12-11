---
status: In Progress
estimation: 2
depends_on: [T20261211-217400]
source: split of T20261123-424791 (HUD shows RCA progress per Slack failure alert)
related: T20261123-424791
description: Add the RCA done/total band cell, red when an alert is unhandled past the grace period
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-346648: HUD band cell `RCA n/m`

## Problem

- Show `RCA 3/5` (done of reported in the last 7 days); red when `rca.unhandled > 0`; hidden when there are no alerts or no state file.
- Done when:
  - Cell has width variants like the other cells (`hud/model.ts` `ciRowVariants` pattern, `hud/model.ts:628`) and degrades to `RCA 3/5` then `3/5`.
  - Honours the HUD off switch and config (`hud/config.ts`); the retired unhandled-CI cell stays retired (d143).

## Test plan

- [ ] `claude plugin test hud`: model tests for each state, red rule, and every width.
