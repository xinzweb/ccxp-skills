---
status: In Progress
estimation: 1
source: owner request, 2026-12-26
description: Do the same task both ways, record the Claude tokens, switch a lane use off by itself under 9 of 10 good
type: feature
related: T20261224-145829
claimed_by: cc1-9f320372:b1f3a8658257f898
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261226-342115: Measure local against Claude; switch off by itself under 9 of 10

## Problem

- **Type**: feature (point 5 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- No saving is shown yet: no change was done twice (`agent-pairing/codefix-pilot.md`), and only 2 of 21 local jobs were judged.

## Design

- For a sample of local jobs the same task is also done by Claude; both token counts and both verdicts go to the scorecard.
- Each use (routing, coding, first pass) keeps its last 10 verdicts and switches itself off under 9 of 10 good.
- Switching off is said once to the owner; one command switches it on again.

## Acceptance

- A bats test: the tenth verdict that drops the rate under 9 of 10 switches the use off; 9 of 10 keeps it on.
- A report prints, per use, the Claude tokens with and without the local lane.
