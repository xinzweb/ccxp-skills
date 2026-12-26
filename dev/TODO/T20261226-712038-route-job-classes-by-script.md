---
status: In Progress
estimation: 1
source: owner request, 2026-12-26
description: Job classes get a lane (local, script, Claude) decided by script, not by reminder
type: feature
related: T20261224-145829
claimed_by: cc1-9f320372:7bf07028ca1c13f5
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261226-712038: Routing to the local lane decided by script

## Problem

- **Type**: feature (point 2 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- The local lane is used only when a model remembers it: 21 local jobs in all (19 done, 2 failed as not JSON), none since 2026-12-24 00:50; only 2 were judged in the scorecard.
- Claude jobs meanwhile (3 days to 2026-12-26): 9,485 sonnet calls, 1,838.7M cached reads, 12.0M output tokens.
- A local job saves only when it removes Claude turns: cost is turns times context.

## Design

- One table gives every job class a lane: `local`, `script` or `claude`.
- In AMBER and RED, `ledger.sh start` refuses a job of a class marked local until one local try was made and checked by its acceptance test.
- The HUD LOCAL cell shows the share of jobs that went local.
- On by default, one off switch; slow is fine in AMBER and RED.

## Acceptance

- A bats test: a local-class start in AMBER without a local try is refused and names the command to run; with a checked try (pass or fail) it starts.
- GREEN and the off switch behave as before.
- The HUD cell has a unit test for the share.
