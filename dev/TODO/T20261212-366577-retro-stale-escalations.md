---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: retro: script Phase 1c's stale escalation rules A and B
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-366577: retro: script Phase 1c's stale escalation rules A and B

## Problem

- **Type**: chore
- Phase 1c: Rule A (key ends `-pr<N>` and that PR is MERGED, via `gh pr view`), Rule B (a `dev/JOURNAL/*T<id>-*.md` exists), the >14-day surfaced list and the three counters are deterministic over `threads.sh list --unresolved` plus the journal dir. Script it (gh behind a fakeable wrapper) printing resolved/surfaced lines and the counts for the Phase 5 and 6 reports.
- Follow `skill-conventions` §9: script under `retro/scripts/`, bats cases in `tests/`, SKILL.md step shortened to one call, behaviour identical.

## Done criteria

- The script lands with bats cases and the SKILL.md prose is replaced by a call (verify: the new `tests/` file, `git diff` of `retro/SKILL.md`).
