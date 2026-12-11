---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: epic E2 (decision d155), next cluster after T20261124-315192
description: Move the persona's Writing a job prompt rules into an agent-pairing doc
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-309837: Persona move 6: Writing a job prompt becomes a pointer

## Problem

- **Type**: chore
- Epic E2, same pattern as T20261124-420719 and T20261124-315192: move the persona-only rules of "Writing a job prompt" into the agent-pairing docs and scripts first, then shrink the persona section to a pointer that keeps the rules that must fire before a doc is opened.
- Measure with `retro/scripts/persona-review.sh size` before and after; add a bats test for the size cap and for each moved rule.

## Done criteria

- Section is a short pointer, behaviour identical, tests green, epic E2 updated with the measured result.
