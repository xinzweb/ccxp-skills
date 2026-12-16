---
status: In Progress
depends_on: [ext:one plugin release ships after the needs merge]
estimation: 2
source: plan from T20261211-372251 (merge needs into depends_on)
related: T20261211-168622
description: One release after the needs-to-depends_on merge, remove the legacy needs: readers and compat text
claimed_by: cc1-9f320372:2e280762894758fe
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261211-503774: Drop the legacy `needs:` reader

## Problem

- T20261211-168622 retired `needs:` (owner decision d101) but kept readers so old task files and older plugin versions still work. After one release has shipped with the migration, remove them.
- Remove only after: `todo-deps.sh migrate` has run in every repo the owner uses, and a grep of their `dev/TODO` finds no `needs:` line.
- Scope: `todo-needs` and its call in `todo-external` (`task/scripts/_lib.sh`), the `needs:` branch in `_sl-queue-json` (`hud/scripts/hud-lib.sh`), `needs:` mentions in `task/scripts/todo-next.sh`, `todo-deps.sh`, `autopilot/scripts/autopilot-state.sh`, `drive/SKILL.md`, `autopilot/SKILL.md`, `lifecycle.md`, `todo/SKILL.md`, `hud/README.md`, and the legacy tests. Keep the lint warning for a stray `needs:` line.
- Done when: no reader of `needs:` remains except the lint warning; tests pass; docs name `depends_on` only. The release itself is the owner's call.

## Trigger

- Registry row `needs-key` in `dev/DEPRECATIONS.md` is the machine-checked trigger: removal in 8.0.0 (proposal; one release after the merge per this task's text, so the owner's answer to Q3 of T20261215-206625 decides).
- The row is deleted in the PR that closes this task (`upgrades.md` section 2).
