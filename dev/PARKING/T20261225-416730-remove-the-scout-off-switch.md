---
status: Parked
estimation: 1
source: owner request, 2026-12-25
type: chore
description: Remove the switch that turns the reading list off (next MAJOR, if it gave no trouble)
related: T20261224-145829
---

# T20261225-416730: Remove the switch that turns the reading list off (next MAJOR)

## Problem

- **Type**: chore
- The reading list (`agent-pairing/scripts/scout.py`) ships on by default from 10.8.0, with a switch to turn it off. Owner rule: a new feature is on by default and keeps an off switch; when it gave no trouble, a later release removes the switch, and that release is a MAJOR (`dev/docs/versioning.md`).
- Registry row: `scout-off-switch` in `dev/DEPRECATIONS.md`.

## Before removing

- [ ] No trouble: the self-watch did not switch it off, and the owner did not turn it off

## Scope

- [ ] Remove `CCXP_SCOUT` and the `scout` key of `ccxp-local.json` (an unknown key refuses every local job, so an old file that still has the key needs a `/migrate` unit or a tolerant reader)
- [ ] Keep the self-watch and "off where the lane is not set up"
- [ ] Docs, tests, registry row
