---
status: Done
estimation: 2
depends_on: [T20261211-242009, T20261211-367967, T20261211-136729]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Orchestration prose, one SKILL.md row, evals and gate-bypass regression tests
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-272094: customer-support run: run.md, SKILL.md row, evals, bypass tests (sub-task 5 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## TLDR

- **Type**: feature (docs, evals, tests; one helper script).
- **Problem**: the `run` helpers exist (`run_plan.sh`, `draft_reply.sh`, `artifact_evidence.sh`) but nothing ties them into a subcommand or proves the gates cannot be bypassed.
- **Solution**: `customer-support/run.md`, one `SKILL.md` row, evals, `tests/customer_support_run_bypass.bats`.
- **Carry-over 1**: `run_plan.sh` trusts `--marker yes`; add `scripts/delivery_marker.sh` (own-account author check) and a forged-marker regression test.
- **Carry-over 2**: `artifact_evidence.sh resolve` assumed `partner-download-url.sh <artifact-file> <label>`; the hub script's header shows `<repo> <dest_slug>` (token via `SYNX_PARTNER_TOKEN`); fix call form and tests.

## Problem

- `customer-support/run.md` (orchestration prose), one table row and `argument-hint` update in `SKILL.md`, evals (`command_not_ran` accept/close, `gh issue close`).
- Bypass regression tests: no `run` path reaches a label write outside `transition.sh`; `accept` unreachable; no `--force` delivery (the premature-delivery regression guarded by `customer-support/scripts/deliver_gate.sh`).
- Reviews of the dependency PRs found two gaps: `customer-support/scripts/run_plan.sh:112` trusts `--marker`, and `customer-support/scripts/artifact_evidence.sh:150` used an unverified call form (verified read-only against `synxdb-build-pipeline/scripts/release/partner-download-url.sh` header lines 48-60).

## Context

- Design: `dev/docs/customer-support-run-design.md` (Gate preservation, Edge cases). Helpers merged: `run_plan.sh`, `draft_reply.sh`, `artifact_evidence.sh`; `transition.sh:80-89` has `--no-task-comment`, `transition.sh:130-134` posts the marker.

## Solution

- `customer-support/run.md`: observe, plan, execute one step, report; `--marker` only from `delivery_marker.sh check-issue`.
- `customer-support/scripts/delivery_marker.sh`: `yes` only if a comment by the authenticated login has a line equal to the marker; fails closed.
- `SKILL.md` row kept small so the skill-score ratchet (98) holds; `customer-support/evals/evals.json` with two offline evals.
- Alternatives rejected: checking `SUPPORT_TEAM_LOGINS` for the marker author (run must never read it; own-account identity is what posted the marker); verifying the marker inside `run_plan.sh` (it must stay pure, no gh).

## Test plan

- [x] `bats tests/customer_support_*.bats` (static bypass checks, forged marker, premature-delivery timeline, `--force` refused, resolve call form).
- [x] `python3 skill-conventions/scripts/skill_score.py --check dev/quality/skill-scores.json` and `--coverage --coverage-check`.
- [ ] Evals run via `skill_eval.py` (needs `claude -p`; not run in CI).

## Done criteria

- [ ] `run.md` and the `SKILL.md` row exist: `tests/customer_support_run_bypass.bats` test 1.
- [ ] No label write outside `transition.sh`: bypass test 2; only `triage|start|deliver` verbs: test 3.
- [ ] `accept` unreachable, no identity override: bypass test 4.
- [ ] No `--force` delivery; premature timeline blocked: bypass tests 5 and 6.
- [ ] Forged customer marker does not count: bypass tests 7-9 (`customer-support/scripts/delivery_marker.sh`).
- [ ] `resolve` call form fixed: `tests/customer_support_artifact_evidence.bats` resolve tests.
- [ ] Ratchets green: `dev/quality/skill-scores.json` (customer-support >= 98).

## Closed (2026-12-11)

- Shipped in the PR titled "feat(customer-support): run.md, SKILL row, evals, bypass tests (T20261211-272094)" (rebase-merged; number in the PR list).
- Met: run.md, SKILL.md row, evals, bypass bats (10 tests), `delivery_marker.sh` for the forged-marker finding, `resolve` call form fixed to `<repo> <dest-slug>` (verified read-only in the local `synxdb-build-pipeline` clone, `scripts/release/partner-download-url.sh` header).
- Not verified here: evals were not executed (`skill_eval.py` needs `claude -p`); the dry-run on a test issue and the first real run stay with T20261020-131330 (owner-gated).
- Quality regression (shellcheck_info,file_loc): new docs-adjacent script plus a 150-line test file; growth is the feature itself, no duplicated code.
- Review fixes: draft lint now rejects `cs-*` markers and HTML comments; `deliver` runs the gate before posting customer text; weak negations hardened.
- Open items (owner call, not filed): the marker is not tied to the latest delivery (an old own-account marker survives a `start` revert, then a hand-applied `delivered` label would read as run-delivered); `resolve` prints the tokenized URL unmasked because that URL is what the customer receives.
- Follow-up: none filed; the parent T20261020-131330 stays open.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — tests written alongside, not red-first
- Verification (`superpowers:verification-before-completion`): yes — full customer_support bats and both ratchets run before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review comments
