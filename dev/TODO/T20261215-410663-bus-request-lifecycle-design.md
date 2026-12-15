---
status: Design
estimation: 1
source: Owner question made in the work profile (session synxdb-team, decision d250, proposed), relayed by bus note, 2026-12-15
depends_on: [T20261215-266416]
related: T20261215-266416
type: research
description: Design a bus request lifecycle (request id, status events back to the requester, anti-bounce rules); ends in a design doc and an owner confirmation
claimed_by: cc1-9f320372:c570c06f25e010d4
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-410663: Bus request lifecycle (design only)

## Problem

- **Type**: research (design only; no implementation under this task)
- Relayed through the work session (owner's question in the work profile, d250, proposed). Owner, verbatim: "or can you actually send a probe message after the previous messenge sent? some protocols avoid infinit bouncing, but ensured delivery and also once that task is resolved (finished, aborted, etc.), the requester can get updates from it? thoughts?"
- The owner asked to design this and confirm. The owner is the final judge, not the work session.
- Proposal to design against:
  - A note may carry `kind=request` and a request id.
  - The receiving side links the id (for example `--bus-ref` on the task or on the ledger row) when it files a task or starts a job.
  - State changes (accepted, in-progress, done with PR and release links, aborted with a reason, declined) emit one structured status line back to the requester.
  - Anti-bounce rules: status events are terminal (they never produce events of their own), at most one per state transition, deduped, delivered as info and not as a prompt, and no auto-replies to free text.
  - Example line: "accepted -> T<id> -> PR #N merged -> released in 7.15.0".
- Delivery proof comes from the receipts task (`T20261215-266416`), so no probe or ping is part of this design.
- Done looks like: a design doc (message fields, state machine, where the id is linked, dedupe and anti-bounce rules, failure cases) is written and the owner has confirmed or amended it. Implementation tasks are filed only after that confirmation.
