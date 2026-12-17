---
status: In Progress
estimation: 1
type: feature
source: owner chat, 2026-12-17
related: T20261212-112084
description: Pick haiku/sonnet/opus per job and per autopilot cycle by a deterministic helper instead of a fixed sonnet default
claimed_by: cc1-9f320372:5575a47a1b736fee
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261217-330525: Auto model picking for ccxp-agent jobs and autopilot cycles

## Problem

- **Type**: feature
- Owner, 2026-12-17: asked "quick q, in the ccxp-agent, do we have auto model picking for subagents?"; the dispatcher answered no; owner: "27 file a task, let's build it".
- Today the model is a fixed default:
  - `agent-pairing/job-prompt.md`: "Default job model is `sonnet` unless the user says otherwise."
  - `agent-pairing/assets/ccxp-agent.md` ("Writing a job prompt"): `general-purpose` on `sonnet`.
  - Autopilot cycle dispatches (`autopilot/dispatch-prompt.md`) name no model, so they run `sonnet` too.
- Suggested rule (dispatcher): haiku for lookups and status probes, sonnet for normal repo work, opus for design, research synthesis and hard debugging; autopilot picks per task from its `estimation` / `type`.
- Overlaps T20261212-112084 (same wish, filed earlier as open design options); this task is the build. Close that one as superseded when this lands.

## Design notes (refine in the design phase)

- A small deterministic helper, e.g. `agent-pairing/scripts/pick-model.sh`:
  - Input: job kind (lookup, status-probe, docs, record-answers, code, research, design, debug, rca, autopilot) and, for autopilot, the task's `estimation` and `type` frontmatter.
  - Output: one of `haiku|sonnet|opus`, plus a one-line reason.
  - Explicit owner choice always wins; an active decision in the decisions log can override the table.
  - Per-profile config override (small JSON, like other ccxp configs); defaults documented.
- Persona text and `agent-pairing/job-prompt.md`: replace "default sonnet" with "pick via the helper; say the chosen model in the ack"; `fork` keeps inheriting the parent model.
- Autopilot: dispatch-prompt / Phase 3 dispatch passes the picked model on the cycle's Agent call and records it in the ledger row (`--agent general-purpose/<model>`).
- Bats tests for the mapping, the overrides and the autopilot estimation mapping; docs updated.

## Constraints

- No release, version bump, tag or publish; stop after merge.
- T20261212-112084 asks that the persona change go in a separate PR left open for owner approval; keep the persona edit in its own PR.
