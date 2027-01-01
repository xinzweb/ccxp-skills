---
status: Parked
estimation: 2
source: upgrades.md, deprecation lifecycle, 2027-01-01
related: [T20270101-134018]
description: Remove the seven old /task verb words in the next MAJOR release
---

# T20270101-158870: Remove the old /task verb words in the next major release

## Problem

- **Type**: chore
- The `/task` router keeps seven older verb words as aliases (`stage`, `top`, `bottom`, `track`, `release`, `hub`, `migrate`); registry row `task-verb-words` in `dev/DEPRECATIONS.md`.
- Removing them breaks a caller that types them, so it goes only into a MAJOR release.

## Done criteria

- [ ] The "Old names" table of `task/SKILL.md`, its workflow step and every sentence in `task/verbs/` about an old word are gone.
- [ ] `task:track` leaves `hooks/ask-skills.txt`; `task:new-link` stays.
- [ ] The dispatcher (`agent-pairing/scripts/dispatch.sh`) no longer treats `task stage` apart.
- [ ] The exemptions in `task_aliases_exempt.json` that name this task are gone, and so is the registry row.
- [ ] Script names and flags are not part of this: `stage.sh`, `migrate.sh` and the rest stay.

## Parked (2027-01-01)

- Waits for the next MAJOR release (owner decision d100000226: a removal always makes the release a major).
