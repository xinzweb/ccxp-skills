---
status: Open
estimation: 1
source: owner request, job 1388, 2026-12-20
type: chore
description: Foundation: shared alias notice helper, lint scaffolding, README Renamed table
---

# T20261220-850180: Foundation: shared alias notice helper, lint scaffolding, README Renamed table

## Problem

- **Type**: chore
- One shared notice helper `_alias/notice.sh <old> <domain> <verb>` prints the single sentence; asserted in a bats test.
- Extend `repo-conventions/scripts/lint_task_aliases.py` so each family PR adds its old names to the replacement table; exemptions carry `why` and `remove_by`.
- README gets the "Renamed" table skeleton. Must merge first: every family task depends on it.
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.
