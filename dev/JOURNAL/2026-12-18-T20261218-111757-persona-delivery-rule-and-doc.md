---
status: Done
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Persona delivery rule (at most 3 lines) and agent-pairing/delivery.md
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-111757: Persona delivery rule (at most 3 lines) and agent-pairing/delivery.md

## Problem

- **Type**: chore
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S3.
- Rewrite the persona's `When results arrive` rule (around `agent-pairing/assets/ccxp-agent.md:198-206`) to run `verify-delivery.sh <report-file>`, relay its output as "job reports X; verified Y; unverified Z", and re-open the job with `SendMessage` on any failure, in every case (owner Q2).
- Net growth of the persona: at most 3 lines (owner Q5).
- Detail lives in a new `agent-pairing/delivery.md` (checks, report fields, relay format, failure handling).
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/agent_pairing.bats` parity case: the persona names `verify-delivery.sh` and `delivery.md`; persona line count grew by at most 3 against the recorded baseline.

## Done criteria

- [x] The code and tests above are merged through the normal gates.
- [x] The design task's matching done criteria are ticked or noted.

## Closed (2026-12-18)

- Shipped in the PR that carries this move: the persona's "When results arrive" rule now runs `verify-delivery.sh --require-delivery` and sends any `FAIL:` back to the job; its job-prompt report line asks for the DELIVERY block; new `agent-pairing/delivery.md`; two parity tests in `tests/agent_pairing.bats`.
- Persona growth: 220 lines (one fewer than before, within the owner's 3-line allowance) and 38408 bytes, 6 under the byte ratchet in `tests/session_brief_hook.bats`; existing text was trimmed to make room and the ratchet (38422) was not raised.
- Not built here: the verifier subagent (T20261218-660507) and the autopilot hook (T20261218-257146).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (parity tests with the persona edit)
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR and /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
