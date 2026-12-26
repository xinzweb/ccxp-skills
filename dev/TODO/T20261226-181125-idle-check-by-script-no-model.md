---
status: In Progress
estimation: 1
source: owner request, 2026-12-26
description: The half-hour idle check runs as a script in one background command and wakes the model only on a finding
type: feature
claimed_by: cc1-9f320372:f6b97c9445b5b97a
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261226-181125: Idle check by script: no model wake without a finding

## Problem

- **Type**: feature (point 1 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- Today, with autopilot off, the persona schedules a `ScheduleWakeup` every 30 minutes that runs two read-only checks and usually finds nothing (`agent-pairing/idle-wake.md`).
  - One such wake is about 3 calls with the whole context: about 0.77M cached read tokens.
  - An idle day is about 37M, about a fifth of the main session's daily average (measured over the 3 days to 2026-12-26).

## Design

- A read-only watcher script runs as one background shell command of the session, loops without a model, and ends with one line per finding only.
  - Findings: an unhandled failed run of a repo in scope, a due routine (list, never claim), a changed usage mode, unread bus notes, a check broken twice in a row.
- One watcher a session; a lock that survives a dead process; reported runs are remembered.
- Interval and off switch as today, plus one switch back to the old way; on by default.

## Acceptance

- No output while nothing is new; one line when a known run id is removed from the remembered list.
- bats cover: finding, no finding, known run, dead lock, mode change, routine, broken gh, switch off.
