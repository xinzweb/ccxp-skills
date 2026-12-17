---
status: Done
estimation: 1
type: feature
source: owner chat, 2026-12-12
description: Let each subagent pick its own model (haiku/sonnet/opus) by job complexity, via a written rubric
claimed_by:
claimed_role:
---

# T20261212-112084: Subagents choose their model by job complexity

## Problem

- **Type**: feature
- Owner request, verbatim: "create a new task for ccxp that each subagent can figure out their own model to run depends on the complexity of the job."
- Today the model is a fixed default, not a per-job judgment:
  - `agent-pairing/assets/ccxp-agent.md:89` ("Writing a job prompt"): `general-purpose` on `sonnet` unless the user says otherwise.
  - `agent-pairing/job-prompt.md:19`: "Default job model is `sonnet` unless the user says otherwise."
  - The dispatcher passes `model` on the Agent call and records `--agent <type>/<model>` in the ledger (`ccxp-agent.md:150`).
  - Autopilot cycle dispatches (`autopilot/dispatch-prompt.md`) name no model of their own, so they inherit the same `sonnet` default.
  - `/drive` Workflow stages and review sub-agents also pick models separately.
- Done looks like: a trivial job runs on a cheaper model, a hard one on a stronger model, and the choice plus its reason is visible in the ledger.

## Design options (not decisions; settle at `/iterate`)

- **Rubric**: one shared complexity rubric or script mapping signals to `haiku` / `sonnet` / `opus`.
  - Signals: task estimation points, change kind from `drive/scripts/classify-change.sh` (docs vs code), file count, risk flags (release, security, delete).
- **Who decides**:
  - The dispatcher, before dispatch; or
  - The job itself, escalating by spawning a sub-agent on a stronger model when it finds the work harder than expected.
- **Record**: chosen model and one-line reason in the ledger (`--agent <type>/<model>` plus a reason).
- **Quota**: interplay with autopilot quota steering (`autopilot/parallel.md`); cheaper models may relieve quota, opus draws more.
- **Override**: an explicit owner choice always wins over the rubric.

## Constraints

- The Agent tool docs say a dispatcher should name a model costlier than its own only when the owner or written instructions ask for it, so the rubric itself must be the written instruction that authorizes it.
- Any persona change this implies (`agent-pairing/assets/ccxp-agent.md`) goes in a separate PR, left open for owner approval; do not merge it unattended.

## Closed (2026-12-17)

- Superseded by T20261217-330525 (auto model picking for ccxp-agent jobs and autopilot cycles): the helper `agent-pairing/scripts/pick-model.sh` answers the rubric, who decides (the dispatcher, before dispatch), the record (ledger `--agent <type>/<model>`) and the owner override.
- The "escalate from inside the job" and quota-steering options were not built; a profile can pin `autopilot` to a model instead.
