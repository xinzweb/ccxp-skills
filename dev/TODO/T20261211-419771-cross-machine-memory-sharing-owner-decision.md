---
status: Open
scheduled: 2026-12-14
estimation: 1
source: gap analysis of T20261021-337802 (problem 4, cross-machine sharing)
related: [T20261021-337802]
description: owner decision on how auto-memory is shared across machines and clones
depends_on: [owner-decision]
---

# T20261211-419771: Cross-machine memory sharing: owner decision

## Problem

- **Type**: research
- T20261021-337802 problem 4 notes memory is per clone (19 of 51 project dirs had one) with no sharing across machines. The task lists "cross-machine sharing: options" as a design question and does not choose.
- Nothing on main addresses it. This is an open owner decision, so no implementation is filed.

## Options

- No sharing: keep memory per clone; promote durable items to skills/docs (already the `/memory-to-skill` route) and accept the rest is local.
- Mirror a memory directory per profile into a private repo or synced folder: simple, but secrets risk and merge conflicts.
- Promote-only: lessons file (see T20261211-135837) is the one shared artifact, memory stays local.

## Done criteria

- The owner picks one option; a follow-up implementation task is filed if it is not "no sharing".
