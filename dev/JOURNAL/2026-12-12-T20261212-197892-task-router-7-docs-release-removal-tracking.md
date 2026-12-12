---
status: Done
estimation: 1
type: feature
depends_on: [T20261212-136834]
source: design T20261212-346021 (PR #334), sub-task 7
related: T20261212-346021
description: task router 7/7: docs, release note, persona PR, 8.0 removal tracking
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-197892: task router 7/7: docs, release note, persona PR, 8.0 removal tracking

## Problem

- **Type**: feature
- Parent: [T20261212-346021](T20261212-346021-task-router-skill-consolidation.md), section "Proposed sub-tasks", item 7 (design merged in PR #334; read its sections 2 to 5 first).
- Scope: README table and "Renamed in 7.8" note, `skill-conventions` recipe, persona PR (`agent-pairing/assets/ccxp-agent.md`, own PR, owner-gated, never auto-merged), MINOR version bump PR (owner-gated: tags, releases and bumps need the owner), and file the parked 8.0 alias-removal task (`dev/PARKING/`).
- "Seven sub-tasks" in the design excludes that parked task (7 plus 1 parked).
- Sized at `/iterate` time; filed at `estimation: 1` by convention.

## Closed (2026-12-12)

- Shipped in PR #357: README "Renamed in 7.8" table, `skill-conventions/router-recipe.md`, `agent-pairing/**` (except the persona) and `tests/agent_pairing.bats` migrated to `/task <verb>`, the `remove_by` lint exemptions deleted (persona stays permanent).
- Parked 8.0 removal filed: T20261212-146673 in `dev/PARKING/` (status Open, stays parked until the 8.0.0 cut).
- Persona PR #358 (`agent-pairing/assets/ccxp-agent.md` only) left open for the owner: not merged, no auto-merge, no approval dispatch. It needs a rebase onto main once #357 is merged.
- Version bump: not done here (not authorized). It was already done by the owner side before this PR: `.claude-plugin/plugin.json` is 7.8.0 (fdec822) with tag `ccxp-skills--v7.8.0` and a GitHub release, so no bump PR is pending; the owner can request any further release step.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (data and test edits follow the doc migration)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats, lints and score ratchet run before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #357 review
