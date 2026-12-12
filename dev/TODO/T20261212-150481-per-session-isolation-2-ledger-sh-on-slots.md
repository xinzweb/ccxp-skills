---
status: In Progress
estimation: 3
depends_on: [T20261212-235218]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 2/7: ledger.sh on slots
claimed_by: cc1-9f320372:82f45ddb83255495
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-150481: per-session isolation 2/7: ledger.sh on slots

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 2 and sections 2 and 4. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `ledger.sh` path resolution via the resolver; pin decisions, authz and repos to the profile dir; per-session counters stay in the slot ledger; `d` counter moves to the decisions file header.
- New commands: `show <label>:<ref>` (read-only cross-slot), `file --md`, `sessions` peek.
- Depends on: sub-task 1 (T20261212-235218).

## Test plan

- [ ] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [ ] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [ ] Related bats files pass locally and CI is green.
