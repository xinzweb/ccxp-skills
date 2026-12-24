---
status: In Progress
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

- [ ] Map of the reading steps (find / extract / script / Claude), linked from `agent-pairing/local-lane.md`
- [ ] Reading list before a job: one local try, time limit, script-checked, never blocks
- [ ] Supervision: script checks, second local opinion, a bounded packet, verdict, scorecard, self-off
- [ ] Queued jobs get their list while they wait
- [ ] Pilot on 10 cases; on by default only with at least 9 of 10 places found and Claude tokens saved
- [ ] Two verbs with the largest reading use it behind the same switch
