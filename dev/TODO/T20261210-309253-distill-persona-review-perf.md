---
status: In Progress
estimation: 1
source: owner request in this conversation, 2026-12-10 ("fix distill perf")
type: bug
claimed_by: cc1-50ac6891:71a857f828aba573
claimed_role: interactive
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
