---
status: In Progress
estimation: 1
depends_on: [T20261212-295227]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 5/7: remove 7.7.0 filtered views and update docs
claimed_by: cc1-9f320372:60961d4287499f0a
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-272832: per-session isolation 5/7: remove 7.7.0 filtered views and update docs

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 5 and sections 5 and 8. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: remove the 7.7.0 filtered views and reconcile filter; update `ledger.md` and `hud-ledger.md`; retire `scope-migrate` only after a release (do not run `scope-migrate --apply`).
- Depends on: sub-task 4 (T20261212-295227).

## Test plan

- [ ] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [ ] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [ ] Related bats files pass locally and CI is green.
