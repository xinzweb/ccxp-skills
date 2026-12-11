---
status: Open
scheduled: 2026-12-14
estimation: 2
source: epic E2 (decision d155), next cluster after T20261124-315192
description: Move the persona's CI failure response and Repo freshness procedures into agent-pairing docs
---

# T20261211-370373: Persona move 3: CI failure response and Repo freshness become pointers

## Problem

- **Type**: chore
- Epic E2, same pattern as T20261124-420719 and T20261124-315192: move the persona-only rules of "CI failure response and Repo freshness" into the agent-pairing docs and scripts first, then shrink the persona section to a pointer that keeps the rules that must fire before a doc is opened.
- Measure with `retro/scripts/persona-review.sh size` before and after; add a bats test for the size cap and for each moved rule.

## Done criteria

- Section is a short pointer, behaviour identical, tests green, epic E2 updated with the measured result.
