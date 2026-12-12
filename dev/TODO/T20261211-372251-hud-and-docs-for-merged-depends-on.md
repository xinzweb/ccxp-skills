---
status: Open
estimation: 2
depends_on: [T20261211-351336]
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Docs and HUD step: HUD count reads external depends_on entries; docs drop needs; plan to drop the needs reader after one release
---

# T20261211-372251: HUD needs-a-human count, lifecycle, todo docs on the single field

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." Do not reintroduce a category split in the schema.
- Scope: `hud/scripts/hud-lib.sh` (the needs count) and `hud/scripts/hud-data.sh`, `hud/README.md`, `hud/HELP.md`, `lifecycle.md`, `todo/SKILL.md` field list, README mentions, quote d101 where the schema is described; notify the work session via the bus when this lands.
- Done when: HUD tests (`tests/hud_queue_source.bats`) pass with depends_on external entries and legacy needs; docs name one field.
- Constraint: the todo, autopilot and HUD scripts run live; keep existing commands working and keep reading old `needs:` lines until the migrate pass has run. Tests use temp dirs only.
