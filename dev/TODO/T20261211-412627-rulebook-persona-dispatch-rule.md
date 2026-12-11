---
status: In Progress
estimation: 1
depends_on: [T20261211-106390, T20261211-419206]
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: ccxp-agent persona rule: dispatch the rule book export after rule changes (slice 3b of T20261112-143063)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-412627: ccxp-agent persona rule: dispatch the rule book export after rule changes (slice 3b of T20261112-143063)

## Problem

- Slice 3b of umbrella T20261112-143063: add the dispatcher rule to the ccxp-agent persona (`agent-pairing/assets/ccxp-agent.md`).
  - When the pending-export notice appears, dispatch one export job running the generic renderer to the configured rule book path, then clear the marker.
  - Document the whole feature once in `agent-pairing/` docs; with the key unset the persona behaves as before.
- Done looks like
  - Persona rule present and within the persona line cap; docs updated; related persona-lint tests green.
