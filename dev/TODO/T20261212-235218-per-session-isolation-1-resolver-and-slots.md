---
status: In Progress
estimation: 2
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 1/7: resolver and slots
claimed_by: cc1-9f320372:e036b5210a3c87c8
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-235218: per-session isolation 1/7: resolver and slots

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 1 and sections 1-2 and 8. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `session.sh slot` and `session.sh ledger-file` resolver, registry `slot` field, slot folder created at register time, `.isolation` flag, and the fail-safe rule.
- Fail-safe: an unresolvable slot never falls back to a shared ledger (no leakage by default).
- Depends on: none. Foundation for sub-tasks 2, 3, 7.

## Test plan

- [ ] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [ ] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [ ] Related bats files pass locally and CI is green.
