---
status: In Progress
estimation: 3
depends_on: [T20261124-177980]
source: epic E3 sub-task (e) follow-up, filed by T20261124-158321
description: remove the Blocked by status value and the compat reader after the one-minor-release deprecation window
claimed_by: cc1-9f320372:2e280762894758fe
claimed_role: interactive
scheduled: 2026-12-07
claimed_session: 6dc8b215
---

# T20261211-125733: Remove `Blocked by` status and the compat reader

## Problem

- **Type**: chore
- Epic E3 (`dev/EPICS/E3-dependency-chain.md`) rollout (e): after the HUD chain display and sweep Phase 2 (T20261124-158321) ship, `Blocked by` is deprecated for one minor release, then removed.
- Do (in the first release after the window): drop `Blocked by` from the allowed `status:` values and the lint, remove the legacy status reader in `task/scripts/_lib.sh` (`todo-deps`), the `sw_blockers` / UNBLOCK path in `task/scripts/todo-sweep.sh`, the legacy `blocks:` reader, and the `Blocked by` clause of the HUD queue bucket in `hud/scripts/hud-lib.sh`; update `lifecycle.md`, `todo/SKILL.md`, `hud/README.md`.
- Gate: every consumer repo has run the migration (T20261124-177980) first; this repo's own files carry no `Blocked by` status.

## Trigger

- Registry row `blocked-by` in `dev/DEPRECATIONS.md` is the machine-checked trigger: removal in 8.0.0 (proposal; the first release after the window per this task's text, so the owner's answer to Q3 of T20261215-206625 decides).
- The row is deleted in the PR that closes this task (`upgrades.md` section 2).
