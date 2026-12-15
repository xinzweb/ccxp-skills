---
status: Design
estimation: 1
source: Owner decision made in the work profile (session synxdb-team, decision d250), relayed by bus note, 2026-12-15
related: T20261215-410663
type: feature
description: Bus delivered-receipts - a mechanical receipt written back to the sender's sent log when a note is handed to the receiving session
claimed_by: cc1-9f320372:0b868f24b4575cad
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261215-266416: Bus delivered-receipts

## Problem

- **Type**: feature
- Relayed through the work session (owner's decision in the work profile, d250, decided). Owner, verbatim: "sure add a \"deliverd-receipts\" would work, in that case, we know the other end received it (or at least the hook picked up the new message)".
- Today a sender cannot tell a note still queued from one the receiving session has seen; the work session asked whether a probe or ping was needed. The owner's answer is receipts, so no probe is needed.
- Shape:
  - When `deliver` hands a note to the receiving session, the bus writes a mechanical receipt (note id, `delivered_at`, receiver session) back to the sender's sent log.
  - A receipt is metadata, not a note: it never wakes a session, is never wrapped in `<ccxp-notes>`, and never invites a reply.
  - The sender sees `queued` then `delivered HH:MM` in `bus read`, in `info` and in the HUD bus cell.
  - Optional: warn when a note stays queued longer than N hours.
- Done looks like: after `deliver`, the sender's `bus read` shows the note as delivered with the time, no new note or wake-up reaches either session, and a note never delivered shows `queued` (and the optional warning past N hours).
- Needs: bats tests in `tests/` (receipt written once, never a note, never wrapped, not duplicated on redelivery) and docs in `bus/SKILL.md`.
- Related design task: `T20261215-410663` (request lifecycle) depends on this one.
