---
status: Done
scheduled: 2026-12-07
estimation: 2
source: epic E2 (decision d155), next cluster after T20261124-315192
description: Move the persona's CI failure response and Repo freshness procedures into agent-pairing docs
claimed_by:
claimed_role:
---

# T20261211-370373: Persona move 3: CI failure response and Repo freshness become pointers

## Problem

- **Type**: chore
- Epic E2, same pattern as T20261124-420719 and T20261124-315192: move the persona-only rules of "CI failure response and Repo freshness" into the agent-pairing docs and scripts first, then shrink the persona section to a pointer that keeps the rules that must fire before a doc is opened.
- Measure with `retro/scripts/persona-review.sh size` before and after; add a bats test for the size cap and for each moved rule.

## Done criteria

- Section is a short pointer, behaviour identical, tests green, epic E2 updated with the measured result.

## Closed (2026-12-11)

- Shipped in PR #183: `agent-pairing/repo-freshness.md` (new), CI procedure already lived in `ci-failure.md`; persona sections shrunk to pointers that keep the owner's quoted rule, the no-publish/promote/tag/release rule, the never-touch-the-owner's-clone rule and the one fetch command.
- Measured with `retro/scripts/persona-review.sh size`: persona 42546 B to 41567 B (-979 B); CI failure response 1230 B to 935 B; Repo freshness 1537 B to 812 B.
- Tests: new bats test in `tests/agent_pairing.bats` (section size caps, persona total under 42000 B, safety rules stay, every moved rule exists in the doc); `bats tests/agent_pairing.bats` green.
- Epic E2 updated with the measured result.
- Quality regression: none (docs and tests only; no code-class probe).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no (docs-class persona text, bats test extended alongside)
- Verification (`ccxp-skills:verification-before-completion`): yes, bats run fresh before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: see PR
