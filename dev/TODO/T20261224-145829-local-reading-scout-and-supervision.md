---
status: Open
estimation: 5
source: owner request, 2026-12-24
description: Move the reading part of the tools to the local lane, checked by script, the rest stays with Claude
related: T20261223-204860, T20261223-185705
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
- [x] Pilot on 10 cases (`agent-pairing/scout-pilot.md`): 15 of 19 places

## Remaining

- [ ] Claude tokens with and without the list on the ten cases (20 Claude runs; not measured)
- [ ] At least 9 of 10 needed places
- [x] On by default where the lane is set up (owner, 2026-12-25, before the two measurements above; the self-watch stays the guard)
