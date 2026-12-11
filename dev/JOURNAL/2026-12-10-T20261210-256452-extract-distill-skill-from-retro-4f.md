---
status: Done
estimation: 3
source: owner request 2026-12-10 (job 1918)
related: T20261124-607534
type: feature
description: Extract the decision distill pipeline from /retro Phase 4f into a /distill skill that /retro calls
claimed_by:
claimed_role:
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

Design approved in-conversation 2026-12-10 (owner request, job 1918); no separate design PR.

## Closed (2026-12-10)

- Shipped in the `/distill` PR (claimed in #17). `distill/SKILL.md` forms: `review` (default), `d<n>`, `apply [d<n>]`.
- `retro/scripts/persona-review.sh` moved to `distill/scripts/persona-review.sh` (new `--ref dN` filter); the old path stays as a wrapper. `/retro` Phase 4f now calls `/distill`.
- Docs: `agent-pairing/decisions.md`, `concepts.md`, `SKILL.md`; README table and count (58). Tests: `tests/persona_review.bats` renamed to `tests/distill.bats` plus `--ref` and wrapper cases; score baseline for `distill` is 100.
- Quality regression (shellcheck_info): the moved persona-review.sh counts as a new file, its existing info-level findings predate this change.
- T20261124-607534 (enforced-by pipeline) is referenced, not closed: its script half is in the moved script and now documented under `/distill`.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, tests added alongside the move
- Verification (`superpowers:verification-before-completion`): yes, bats, score, coverage and lint runs before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
