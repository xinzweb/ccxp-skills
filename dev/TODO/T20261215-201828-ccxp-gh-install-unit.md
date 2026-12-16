---
status: In Progress
scheduled: 2026-12-14
estimation: 2
depends_on: [T20261215-116210]
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: a /migrate unit that installs the ccxp-gh binary, can be declined, and rolls back by setting the link aside
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-201828: Retrofit a declinable install unit for ccxp-gh (7.17.0)

## TLDR

- **Type**: feature (code: one migration unit plus bats)
- **Problem**: 7.15.0 turned the gh and git wrappers into forwarders to a binary that nothing tells the owner to install.
- **Solution**: unit `7.17.0-ccxp-gh-install`: detect when the binary is missing or older than the stamp, ask install or skip, apply runs `_gh/go/install.sh`.

## Problem

- `README.md:376-383` documents `bash _gh/go/install.sh`; no nudge, unit or release note carried it (T20261215-206625 D5).

## Solution

- Unit file `migrate/migrations/7.17.0-ccxp-gh-install.sh` (renamed at bump if the release number moves).
- `detect`: binary missing or its reported version differs from the repo stamp, and no recorded skip. `questions`: install or skip. `answer skip` records the skip. `apply`: `_gh/go/install.sh`; fails clearly without a Go toolchain and leaves the question open. `verify`: binary runs. `rollback`: sets the installed link aside, never deletes.
- The binary already reports its version (`ccxp-gh version` prints `ccxp-gh <n>`, `_gh/go/main.go:46-47`); define the stamp file in the repo the unit compares against.
- Alternatives rejected: a README note only (it is why 7.15.0 had no carrier); a separate upgrade-actions file with its own nudge (two mechanisms).

## Test plan

- [ ] bats `tests/migrate_ccxp_gh.bats`: detect true when missing; skip makes it not due; apply with a stub installer; rollback sets aside; apply without toolchain fails and keeps the question.

## Done criteria

- [ ] Unit exists, covered by `tests/migrate_ccxp_gh.bats`.
- [ ] `migrate/SKILL.md` lists it under units shipped; `README.md` install text points at `/migrate`.
- [ ] The unit compares the reported version with the repo stamp (test in the same bats file).

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.
