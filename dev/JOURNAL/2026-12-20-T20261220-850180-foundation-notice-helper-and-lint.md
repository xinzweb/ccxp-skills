---
status: Done
estimation: 1
source: owner request, job 1388, 2026-12-20
type: chore
description: Foundation: shared alias notice helper, lint scaffolding, README Renamed table
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-850180: Foundation: shared alias notice helper, lint scaffolding, README Renamed table

## Problem

- **Type**: chore
- One shared notice helper `_alias/notice.sh <old> <domain> <verb>` prints the single sentence; asserted in a bats test.
- Extend `repo-conventions/scripts/lint_task_aliases.py` so each family PR adds its old names to the replacement table; exemptions carry `why` and `remove_by`.
- README gets the "Renamed" table skeleton. Must merge first: every family task depends on it.
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.

## Closed (2026-12-20)

- Shipped in the foundation PR of T20261220-277266: `_alias/notice.sh` (one-line notice, asserted in `tests/alias_notice.bats`), `lint_task_aliases.py` learns `ALLOWED_NEXT` (an old name that is also a router) and a `<verb>` pass-through replacement, README "Renamed" table skeleton.
- Family PRs add their old names to the lint table, their exemptions (`why` plus `remove_by` T20261220-170310), DEPRECATIONS rows and README rows.

## Skills invoked

- TDD: yes, tests first for the helper and lint mechanisms
- Verification: yes, local lints and bats before the PR
