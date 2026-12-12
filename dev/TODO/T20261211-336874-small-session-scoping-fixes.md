---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 8 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-599533]
description: Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-336874: Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks

## Problem

- **Type**: feature (sub-task 8 of T20261211-307689; design in that file)
- The minor shared-state items of the umbrella inventory (section 5).

## Scope

- Idle wake `next-at` per session: `ccxp-idle/<label>/next-at`.
- Rule-book surfaced stamp per session id.
- Alerts check runs only in the oldest live session (decided Q7); others return not due.
- One lock file each around the persona refresh write and the terms write.
- Authz stays profile-wide, no per-repo override (decided Q8).

## Test plan

- [ ] Bats: two registered sessions, only the oldest passes `alerts-due.sh check`; idle wake files separate; concurrent terms writes lose nothing.

## Done criteria

- [ ] Each item above covered by a test; no profile-wide state left that two sessions overwrite.
