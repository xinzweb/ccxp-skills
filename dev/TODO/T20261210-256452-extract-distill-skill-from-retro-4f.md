---
status: In Progress
estimation: 3
source: owner request 2026-12-10 (job 1918)
related: T20261124-607534
type: feature
description: Extract the decision distill pipeline from /retro Phase 4f into a /distill skill that /retro calls
claimed_by: cc1-50ac6891:4404a7a56c313102
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261210-256452: Extract /distill skill from /retro Phase 4f

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner: "can you refactor that logic out as a separate /distill skill and let the /retro skill call it?"
- The distill pipeline (decisions, persona, skill, script) lives inline in `retro/SKILL.md` Phase 4f, `retro/scripts/persona-review.sh` (`bucket`, `tasks`, `retire-enforced`), `agent-pairing/decisions.md` "Retro: distill and retire" and `agent-pairing/concepts.md`.
- Wanted: a `distill/` skill (`/distill`, `/distill apply`, `/distill <d-ref>`), scripts moved with the old retro path kept as a wrapper, `/retro` Phase 4f calling `/distill`, docs and README updated, BATS moved or added, then a release.
- Rules kept exactly: retire or consolidate only with owner approval, except `retire-enforced` (d155); never writes secrets.
- Folds in T20261124-607534 (its script half is already in `persona-review.sh`; this task closes it by documenting it under `/distill`).
