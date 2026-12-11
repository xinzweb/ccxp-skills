---
status: In Progress
estimation: 2
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Generic rule book renderer: ccxp-decisions.json to markdown grouped by tier codes (slice 3a of T20261112-143063)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-106390: Generic rule book renderer: ccxp-decisions.json to markdown grouped by tier codes (slice 3a of T20261112-143063)

## Problem

- Slice 3a of umbrella T20261112-143063: ship a generic renderer in the plugin.
  - Input: the decisions log (`ccxp-decisions.json`, format in `agent-pairing/decisions.md`). Output: a markdown rule book grouped by tier codes.
  - Tier codes and titles come from an optional config file passed in; no company or customer names baked in.
- Scope
  - Deterministic output (stable order, no timestamps); only active decisions are rendered.
  - Designed from this repo's decisions-log schema alone; bats tests with a synthetic fixture (no company or customer data).
- Done looks like
  - Same input yields byte-identical output; superseded and retired entries are excluded; bats green.
