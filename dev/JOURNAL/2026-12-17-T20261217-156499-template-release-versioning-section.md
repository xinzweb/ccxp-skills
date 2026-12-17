---
status: Done
estimation: 1
source: owner request 2026-12-17 (decision d100000184 [repo:ccxp-skills]; "110 go")
type: chore
description: Add an optional generic Release & Versioning section to the guidelines template
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-156499: Add a Release & Versioning section to the guidelines template

## Problem

- **Type**: chore
- Owner (2026-12-17): "do we have a template for a new /repo-conventions setup on the Major/Minor/Patch version bumps? We should update that guideline template to follow our new definition."
- `repo-conventions/templates/guidelines.md` (what `sync` stamps into a new repo) had no versioning section; only `dev/guidelines.md` of this repo carried the rubric (T20261217-207515).
- Done:
  - the template has a short, optional "Release & Versioning" section with the same three rows (MAJOR, MINOR, PATCH) as `dev/guidelines.md`;
  - it is generic: no ccxp-specific paths; `plugin.json` appears only as an example;
  - a repo with no versioned releases deletes the section (stated in it);
  - a stamped `guidelines.md` stays under its 8 KB cap.

## Closed (2026-12-17)

- PR #638 merged: `repo-conventions/templates/guidelines.md` has an optional `## Release & Versioning` section with the same three rows as `dev/guidelines.md`, generic wording, `plugin.json` only as an example; a stamped guidelines file is 7244 bytes (cap 8192).
- The task was filed and staged in the PR itself, as T20261217-207515 was.

## Skills invoked

- `/address-pr`, `/task new` (filing rules), `/drive` close mechanics (`close-move.sh`, `verify-close.sh`)
