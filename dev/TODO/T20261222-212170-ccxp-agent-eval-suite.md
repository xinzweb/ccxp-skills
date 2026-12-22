---
status: In Progress
estimation: 3
source: maintainer request, 2026-12-22
description: A claude plugin eval suite of ten cases for the ccxp-agent dispatcher persona, with graders proven able to fail and a two-case trial
claimed_by: cc1-9f320372:b4351b4245c5ff0a
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261222-212170: eval suite for the ccxp-agent dispatcher persona

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Nothing checks the behaviour of `agent-pairing/assets/ccxp-agent.md`: a wording change can undo an earlier correction unnoticed.
  - `*/evals/evals.json` covers skills in an older format, not the persona.
- Done: ten invented cases for `claude plugin eval`, each grader shown to reject a bad answer, a two-case trial with its cost, and the limits written down.
  - Not in scope: the full run, a CI gate, a release or version bump.
