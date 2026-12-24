---
status: In Progress
estimation: 5
source: owner request, 2026-12-24
description: Move the reading part of the tools to the local lane, checked by script, the rest stays with Claude
related: T20261223-204860, T20261223-185705
claimed_by: cc1-9f320372:7de3ec48269efa63
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261224-145829: Local reading for the tools: map, reading list before a job, pilot, supervision

## Problem

- **Type**: feature
- The owner asked to move the reading part of our tools (skills, ccxp-agent) to the local agent and keep the rest on Claude.
- About half of what jobs read for the first time is search and file output, mostly while a job gets its bearings.

## Scope

- [x] Map of the reading steps, linked from `agent-pairing/local-lane.md` (`agent-pairing/reading-map.md`)
- [x] Reading list before a job: one local try, time limit, script-checked, never blocks (`scripts/scout.py`)
- [x] Supervision: script checks, second local opinion, a bounded packet, verdict, scorecard, self-off
- [x] Queued jobs get their list while they wait (`scout.py run --queued`, reminder in RED)
- [x] Two verbs with the largest reading use it behind the same switch (`drive`, `pr address`)
- [x] Pilot on 10 cases (`agent-pairing/scout-pilot.md`): 15 of 19 places, so it stays off

## Remaining

- [ ] Claude tokens with and without the list on the ten cases (20 Claude runs; not measured)
- [ ] At least 9 of 10 needed places; then `DEFAULT_ON` in `scout.py`
