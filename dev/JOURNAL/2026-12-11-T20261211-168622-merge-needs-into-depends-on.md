---
status: Done
estimation: 1
source: owner conversation, 2026-12-11 (decision d101)
depends_on: [T20261211-351336, T20261211-203504, T20261211-372251]
related: T20261211-125733
description: Retire the `needs:` field; `depends_on:` holds every dependency (task ids and external conditions) and /drive chases all of them
---

# T20261211-168622: Merge `needs:` into `depends_on:` and make /drive chase every dependency

## Problem

- **Type**: feature
- Two near-identical dependency fields exist today: `depends_on:` (task ids) and `needs:` (human-only conditions: `human`, `vpn`, `owner-decision`, `person:<alias>`, `ext:<text>`).
- Owner: "I'd like to narrow our terms, e.g. depends_on/needs, what's the difference? I only require one of them."
- Owner: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive."
- Today a gated task (non-empty `needs:`) is silently skipped by auto-pick (`todo-gated`); nothing pushes the external condition forward.
- Done: one field, one vocabulary, and `/drive` / autopilot actively push every dependency.

## Design

- **Decision d101** (repo:ccxp-skills, supersedes d100): "Task dependencies use depends_on only: needs is retired and merged into it; no split between task ids and external conditions; /drive (ccxp-agent) chases every dependency, task or external condition, and tries to push it forward."
- **Schema**
  - Retire `needs:`; `depends_on:` lists task ids and external conditions alike (e.g. `owner-decision`, `vpn`, `person:<alias>`, `ext:<text>`), with no category split in the schema.
  - A migrate pass moves existing `needs:` entries into `depends_on`; tolerate `needs:` on read for one release, then drop it.
- **Behavior**
  - A task id dependency is driven as today (first open leaf, PR #210).
  - An external condition gets an active push, not a silent skip: surface or ask the owner, draft the message, check the condition.
  - Existing guardrails stay: no messages to third parties or customer-visible posts without the owner's yes; no Synx-Data-Labs repo access from the home session (d98).
  - Where a push needs the owner, it becomes an owner question, not a skip.
- **Touch points** (verify on main when implementing)
  - `todo/scripts/todo-deps.sh` (migrate currently writes `needs`; leaf/chain)
  - `todo/scripts/_lib.sh` `todo-gated` / `todo-needs`
  - `autopilot/scripts/autopilot-state.sh` `top` / `pickable`
  - HUD "needs a human" count (PR #216; `hud/scripts/hud-data.sh`)
  - `lifecycle.md`, `todo/SKILL.md` field list, `drive/SKILL.md` Phase 6 (and the auto-pick gate line)
  - lint allowlist (`repo-conventions/scripts/lint_tasks.py`), `repo-conventions/templates/task.md`
- **Related**
  - T20261211-125733 (remove `Blocked by` compat reader) touches the same readers; sequence or combine as the implementer sees fit.
  - A bus note told the work session the schema will change once more; notify it when this lands.
- **Split (2026-12-11, autopilot)**: filed as four sub-tasks in order: T20261211-215356 (schema, lint, migrate), T20261211-351336 (gate and pick), T20261211-203504 (/drive chase), T20261211-372251 (HUD and docs). This task closes when all four land.
- **Estimation**: filed at 1 per convention; likely 3-5 once iterated, and autopilot may split it later.

## Closed (2026-12-11)

- All four sub-tasks landed: T20261211-215356 (PR #232), T20261211-351336 (PR #235), T20261211-203504 (PR #240), T20261211-372251 (PR #241); the split itself in PR #230.
- Result: `depends_on:` holds task ids and external conditions alike, `/drive` chases every entry (d101); `needs:` is retired and its reader goes after one release (T20261211-503774).
