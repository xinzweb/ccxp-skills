---
status: In Progress
estimation: 1
source: owner request, 2026-12-30, first batch of a review of ccxp ("535 做"), point 5
description: Local lane keeps a right answer with text around its JSON, and judges memory by the sum with a guard during a run
type: bug
related: T20261227-136118, T20261226-246737
claimed_by: cc1-9f320372:74683ad3ecdba1e3
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-420751: Local lane: keep a right answer, judge memory by the sum

## Problem

- **Type**: bug
- A right answer can be thrown away: an `extract` run got a complete, right JSON array with one sentence before it and failed as `check-not-json` (2026-12-27)
  - Since v10.12.0 (T20261227-136118) `extract` takes the text off; the report does not say so, and `picture` and `batch` replies still fail on a sentence before their JSON
- `local-job.py room <GB>` refuses as soon as one other program holds more than 8 GB, also when the sum plainly fits (a 32 GB virtual machine plus a 20 GB job on a 128 GB Mac at pressure level 1)
- Owner's rule, 2026-12-30: 「我这里的原则是，你要注意内存的使用。不要用超了。」 (watch the memory use, never overrun it)
