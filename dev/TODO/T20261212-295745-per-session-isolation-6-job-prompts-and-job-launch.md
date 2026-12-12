---
status: In Progress
estimation: 2
depends_on: [T20261212-150481]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 6/7: job prompts, job-launch and persona
claimed_by: cc1-9f320372:6a9b225bd62de11f
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-295745: per-session isolation 6/7: job prompts, job-launch and persona

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 6 and sections 2 and 7. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `CCXP_LEDGER_FILE` in the start/finish lines, `job-launch.sh` always forwards `CCXP_SESSION` and `CCXP_LEDGER_FILE` and names jobs `<label>.j<job>-...`, `reconcile --alive-from-agents` label match, `Ledger:` footer via `file --md`.
- Persona (`agent-pairing/assets/ccxp-agent.md`) edits go in their OWN separate PR left open for the owner's approval; never merged by an agent, never mixed into the merged PR.
- Depends on: sub-task 2 (T20261212-150481).

## Test plan

- [ ] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [ ] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [ ] Related bats files pass locally and CI is green.
