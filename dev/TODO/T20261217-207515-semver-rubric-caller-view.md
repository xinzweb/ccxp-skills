---
status: Open
estimation: 1
source: owner decision d100000184 [repo:ccxp-skills], this conversation 2026-12-17
type: chore
description: Rewrite the SemVer rubric in dev/guidelines.md to the caller-view definition
---

# T20261217-207515: Rewrite the SemVer rubric to the caller-view definition

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: chore
- Owner decision d100000184 [repo:ccxp-skills], quoted: "i want to define major version bump when we introduce breaking changes, e.g. renamed a published skills, changed on disk configuration file schema, etc. adding new commands, changing behavior of an existing skills doesn't count as breaking changes. ... Removing information from UI also account as breaking changes, but adding or changing existing set of info doesn't count."
- The current rubric in `dev/guidelines.md` ("SemVer Classification Rubric") counts any behaviour change to an existing skill as MAJOR, which contradicts the decision.
- Approved wording (owner: "94 update the rubric"):
  - **MAJOR**: anything that breaks what a user or script already relies on: a published skill or command renamed or removed; an on-disk config or state file schema changed so old files or readers break (ships a /migrate unit); information removed from the UI (HUD, reports).
  - **MINOR**: new skills, commands, flags or optional config keys; changed behaviour of an existing skill; new or changed information shown.
  - **PATCH**: fixes with no visible change.
- Keep most-severe-wins, the plugin-wide single version, and the persona-rename example under MAJOR.
- Done: the rubric is rewritten and every file that restates it (`migrate/scripts/release-checklist.sh`, `upgrades.md`, release text in skills) agrees; the owner reviews the wording before merge.
