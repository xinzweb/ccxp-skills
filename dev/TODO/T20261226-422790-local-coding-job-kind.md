---
status: In Progress
estimation: 1
source: owner request, 2026-12-26
description: Local coding as a job kind; the local model writes in a throwaway clone, one Claude job reviews and merges
type: feature
claimed_by: cc1-9f320372:d0f42ffb9455d99d
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261226-422790: Local coding as a job kind

## Problem

- **Type**: feature (point 3 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan; the local model may write, a Claude agent reviews and merges.
- The code-fix pilot passed the hidden tests 13 of 13, with a repair at review for 5 of 13, and showed no saving: a full Claude agent ran around every change (`agent-pairing/codefix-pilot.md`).

- The pilot ruled out a `codefix` job kind while no saving was shown; the owner's approval of this plan on 2026-12-26 reverses that.
  - The saving is still unmeasured: T20261226-342115 measures it, and the kind switches itself off under 9 of 10 good.

## Design

- Build on `agent-pairing/evals/local-lane/codefix.py` and its sandbox rules.
- The task file is the description; the model works in a throwaway clone; the named tests must pass.
- ONE Claude job reviews and merges several diffs together, so the review cost is shared.
- Never for secrets, hooks, release or migration scripts; on by default, one off switch.

## Acceptance

- A job of the new kind produces a diff and a test result without any Claude turn until review.
- The refused paths are refused (bats).
- Claude tokens per merged change are recorded next to the direct way (task T20261226-342115).
