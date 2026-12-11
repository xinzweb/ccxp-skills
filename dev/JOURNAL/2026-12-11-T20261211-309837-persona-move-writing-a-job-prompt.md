---
status: Done
scheduled: 2026-12-14
estimation: 2
source: epic E2 (decision d155), next cluster after T20261124-315192
description: Move the persona's Writing a job prompt rules into an agent-pairing doc
claimed_by:
claimed_role:
---

# T20261211-309837: Persona move 6: Writing a job prompt becomes a pointer

## Problem

- **Type**: chore
- Epic E2, same pattern as T20261124-420719 and T20261124-315192: move the persona-only rules of "Writing a job prompt" into the agent-pairing docs and scripts first, then shrink the persona section to a pointer that keeps the rules that must fire before a doc is opened.
- Measure with `retro/scripts/persona-review.sh size` before and after; add a bats test for the size cap and for each moved rule.

## Done criteria

- Section is a short pointer, behaviour identical, tests green, epic E2 updated with the measured result.

## Closed (2026-12-11)

- Shipped in the T20261211-309837 PR. Persona 37282 B to 36873 B (-409 B, 215 to 212 lines): Writing a job prompt 3195 to 2786 B. Measured with `retro/scripts/persona-review.sh size`. Detail moved to `agent-pairing/job-prompt.md`.
- Moved: why a prompt must stand alone, the `description` vs `[#<n>]` tag explanation, when to use an own-clone job, agent type choices and the default model. Kept in the persona (not weakened): repo context block first, the two ledger lines, no questions plus `NEEDS INPUT`, no Workflow or ScheduleWakeup and a 10-line report, the `[#<n>]` tag rule for jobs and sub-agents, the own-clone line, the delete-ban line, secrets, no bypass, all checks, authorized-only merge/push/release, attribution lines, slash commands run verbatim, task per job, and the `Explore`/`Plan` skip-CLAUDE.md warning.
- Smaller saving than earlier moves by design: the section was already mostly rules that must fire before a doc is opened. Epic goal 40000 B now rests on further clusters (ccxp, retro, ipm, todo).
- Tests: `bats tests/agent_pairing.bats tests/agent_pairing_jobs.bats tests/terms.bats` (new test: size cap and every kept and moved rule).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (bats test added alongside)
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review
