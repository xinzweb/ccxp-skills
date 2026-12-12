---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 6 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-599533, T20261211-186336]
description: HUD session view: label chip, per-session jobs cell, +N other sessions
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-369114: HUD session view: label chip, per-session jobs cell, +N other sessions

## Problem

- **Type**: feature (sub-task 6 of T20261211-307689; design in that file)
- Show the session in the HUD (umbrella section 5, HUD).

## Scope

- Chip with the session label and `+N other sessions` when more than one is live.
- Jobs cell shows this session's count; the detail view shows the profile total.

## Test plan

- [ ] HUD tests: chip and counts with two registered sessions; unchanged output with one.

## Done criteria

- [ ] HUD shows label chip and per-session jobs count; tests pass.
