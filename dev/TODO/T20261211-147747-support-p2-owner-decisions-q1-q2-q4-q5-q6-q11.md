---
status: Open
estimation: 1
source: autopilot cycle 2026-12-11, T20261012-949870 stopped on unanswered open questions
related: T20261012-949870
type: research
depends_on: [owner-decision]
---

# T20261211-147747: owner decisions for support P2 reporter (Q1, Q2, Q4, Q5, Q6, Q11)

## Problem

- **Type**: research
- `T20261012-949870` (support P2 reporter engine, dry-run) lists open questions its text does not answer; the engine's behavior depends on them.
- Unanswered, need an owner answer:
  - Q1: customer-facing language and tone (English only?) and who approves the template wording.
  - Q2: is a date-only `deadline:` enough, or is a time plus timezone needed for the hourly bands.
  - Q6: hourly cadence: a new comment each time, or edit one status-board comment (only "recommended": edit plus heartbeat, new comment on state change and daily).
  - Q11: should internal Slack mirror every customer post, or only escalations (past due, at risk, failures).
- Assumed in the task text, need owner confirmation:
  - Q4: daily and 4h updates pause overnight and on weekends; hourly never pauses.
  - Q5: past due: hourly for 24h, then 4h.
- Done: each question answered in a comment block appended to `T20261012-949870` by the owner (or a follow-up edit), then `/drive T20261012-949870` can proceed.
