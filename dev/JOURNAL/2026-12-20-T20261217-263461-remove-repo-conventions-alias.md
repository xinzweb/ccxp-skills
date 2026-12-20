---
status: Done
scheduled: 2026-12-14
estimation: 2
source: T20261217-108227 (the alias is announced there; removal waits for the next MAJOR)
related: T20261217-108227
type: chore
description: Remove the deprecated /repo-conventions alias skill in the next MAJOR release
---

# T20261217-263461: Remove the `/repo-conventions` alias in the next MAJOR

## Problem

- **Type**: chore
- Registry row `repo-conventions-alias` in `dev/DEPRECATIONS.md` (kind `name`, `since: next`, `remove in: next MAJOR`): `/repo-conventions` became `/repo conventions` and stays a one-line-notice alias until the next MAJOR release.
- Parked until a MAJOR is planned: the owner decides when to cut one (`upgrades.md` section 2); the weekly review lists it under "Waiting for a MAJOR".
- Done when, in the MAJOR's PR:
  - `repo-conventions/SKILL.md` and `repo-conventions/scripts/deprecated.sh` are deleted, and the row is deleted from `dev/DEPRECATIONS.md`;
  - the three `repo-conventions` entries (`remove_by` this task) are gone from `repo-conventions/scripts/task_aliases_exempt.json`, and `tests/repo_conventions_alias.bats` loses its alias tests (the routing tests stay);
  - the README row for `repo-conventions` is gone, and the release notes list it under "Removed";
  - the verb's scripts and templates either stay in `repo-conventions/` as a plain library (then drop it from `dev/quality/script-exemptions.txt` if listed, and check `claude plugin validate .` for the directory without a `SKILL.md`) or move under `repo/` with every path updated (`grep -rn repo-conventions/` over tests, CI, actions and skills).

## Journal

- Done in the 10.0.0 release PR: alias skill, notice helper, registry row, exempt entries, alias tests and README row removed; `repo-conventions/` stays as a plain library (scripts and templates, no `SKILL.md`); `claude plugin validate .` passes with zero warnings.
