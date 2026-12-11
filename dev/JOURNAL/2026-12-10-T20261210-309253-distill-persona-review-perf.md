---
status: Done
estimation: 1
source: owner request in this conversation, 2026-12-10 ("fix distill perf")
type: bug
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261210-309253: Fix distill persona-review.sh perf (overlap and bucket)

## Problem

- **Type**: bug
- `distill/scripts/persona-review.sh bucket` (and `overlap`) ran over 25 minutes on 89 active decisions without finishing.
- Cause: `pr-overlap` forks `pr-words` plus a `grep` per decision word, per persona line.
- `bucket` and `tasks` also fork several `jq`/`grep` processes per decision.
- Done: both steps under about 10 s on about 100 decisions, byte-identical output, BATS regression and equivalence tests, and the same pattern checked in `tasks`, `retire-enforced`, `commands`.
- Then cut the next ccxp-skills release (series per d229).

## Closed (2026-12-10)

- Shipped in PR #27 (perf fix) and the claim PR #25; released afterwards (series per d229).
- Result: 100 decisions against the shipped persona: overlap 0.1 s, bucket 0.7 s, commands 0.6 s, tasks 2.0 s (before: about 9 s per decision, over 25 min for 89).
- Output byte-identical (golden fixtures from the old script); a newline in a decision text is now one row instead of garbage rows.
- Audit: `tasks` read the ledger once per row (fixed); `commands` inherits `bucket`; `retire-enforced` forks only per decision with `enforced-by` (gh/git inherent, unchanged); `list` still spawns two shells per decision for the age (not in scope, about 0.5 s per 100).
- Quality probe: shellcheck 0 errors, 0 warnings; no regression.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, equivalence fixtures generated from the old script first, then the rewrite
- Verification (`superpowers:verification-before-completion`): yes, old-vs-new compare and bats at each step
- Systematic debugging (`superpowers:systematic-debugging`): yes, CI-only failure traced to the argv size limit
- Receiving code review (`superpowers:receiving-code-review`): yes, 3 findings fixed, 3 answered
