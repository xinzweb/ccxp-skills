---
status: In Progress
estimation: 2
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Schema step: depends_on accepts external condition entries; needs: still read; migrate moves needs into depends_on
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-215356: depends_on holds external conditions: lint, reader, migrate pass

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." Do not reintroduce a category split in the schema.
- Scope: `repo-conventions/scripts/lint_tasks.py` (depends_on accepts task ids plus condition tokens `human`, `vpn`, `owner-decision`, `person:<alias>`, `ext:<text>`, reusing the `check_needs` rules; `needs:` still linted but flagged deprecated), `repo-conventions/templates/task.md`, `todo/scripts/_lib.sh` (one shared reader `todo-external` returning the non-id depends_on entries plus legacy `needs:` items; `todo-deps` keeps returning only ids), `todo/scripts/todo-deps.sh migrate` and `todo_deps_migrate.py` (write external entries to depends_on, not needs; a `needs:` migrate mode moves existing lines).
- Done when: lint tests cover both forms; `todo-external` bats tests; migrate bats tests (temp dirs) move `needs:` into `depends_on:`; old files still read.
- Constraint: the todo, autopilot and HUD scripts run live; keep existing commands working and keep reading old `needs:` lines until the migrate pass has run. Tests use temp dirs only.
