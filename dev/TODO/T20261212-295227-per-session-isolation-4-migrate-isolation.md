---
status: In Progress
estimation: 3
depends_on: [T20261212-150481]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 4/7: migrate-isolation
claimed_by: cc1-9f320372:a2a06f92d4831632
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-295227: per-session isolation 4/7: migrate-isolation

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 4 and section 6 (migration, backup, rollback) and Q5. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `migrate-isolation` with a content classifier (no blanket default), dry run with a review list, `--apply` with backup, rollback, old-plugin stray-ledger warning; bats on a scratch profile with unscoped, ambiguous and cross-repo fixtures.
- Hard limit: never run `--apply` or any write against the owner's real files; the owner runs it on the live profile after a release.
- Depends on: sub-task 2 (T20261212-150481).

## Test plan

- [ ] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [ ] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [ ] Related bats files pass locally and CI is green.
