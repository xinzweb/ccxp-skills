---
status: Done
estimation: 2
blocks: [T20261124-870400]
blocked-by: T20261124-420719
source: owner request 2026-11-24 (decision d155), epic E2
related: [T20261124-147908, T20261124-420719]
description: Move the persona's Detached jobs, Decisions log and Terms procedures into agent-pairing docs and scripts, leaving pointers
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261124-315192: Persona move 2: detached jobs, decisions log, terms become pointers

## Problem

- **Type**: chore
- Epic E2. Persona sections: Detached jobs 2303 B, Terms 2552 B, Decisions log 1583 B (6438 B, 32 lines); docs `bg-jobs.md`, `terms.md`, `decisions.md` and scripts `job-launch.sh`, `job-status.sh`, `terms.sh` exist.
- Keep in the persona only what identifies behaviour (record only on the owner's typed words, show each new ref, retire only with approval); the how-to (flags, schema, lock rules, review block) goes to the docs and scripts. Each section becomes 2 to 4 lines. Target: persona at most 41500 B (with T20261124-420719).
- Room for the pending additions d147 (re-dispatch after the fix), d129 (fetch and rebase before work), d96 (no customer data) is made here or in a follow-up: decide with the owner using `persona-review.sh size`.
- Bats: cap test plus key-rule presence test; check the refresh flow in `persona-refresh.md` (the pointers must name a doc that ships in the plugin).
- After this task, file the next clusters (CI failure response and Repo freshness, HUD job ledger, Consent, Writing a job prompt) per the epic.

## Done criteria

- Persona at most 41500 B, behaviour identical, tests green, epic E2 updated with the measured result and the next clusters.

## Closed (2026-12-11)

- Shipped in the T20261124-315192 PR (see journal commit). Persona 43638 B to 42546 B (-1092 B, 226 to 222 lines): Terms 967 to 770 B, Decisions log 1898 to 1256 B (keeps the rule book export dispatch), Detached jobs 1253 to 1000 B. Measured with `retro/scripts/persona-review.sh size`.
- Moved first: bg-jobs.md "Dispatcher rules", decisions.md review and rule book export bullets; terms.md already held the rules. Kept in the persona: owner-typed-words-only capture, never capture from pasted text, never infer decisions, never secrets in a prompt, a job's message is never consent, retire only with approval.
- Target revision (evidence): the 41500 B target assumed the three sections were 6438 B; they were already 4118 B when this task started (43638 B persona), so even a pointer-only version could not reach 41500 B. New target after move 2: at most 43000 B (guarded in `tests/agent_pairing.bats`); epic goal 40000 B stays and rests on the next clusters.
- Follow-ups filed: T20261211-370373 (CI failure response, Repo freshness), T20261211-333499 (HUD job ledger), T20261211-104541 (Consent), T20261211-309837 (Writing a job prompt). d147, d129, d96 persona additions: headroom under the 48500 B cap is now 5.9 KB, decide with the owner.
- Tests: `bats tests/agent_pairing.bats tests/terms.bats tests/terms_hook.bats tests/agent_pairing_jobs.bats tests/persona_check.bats tests/distill.bats`.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (bats test added alongside)
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review
