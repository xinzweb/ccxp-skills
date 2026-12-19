---
status: In Progress
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Persona delivery rule (at most 3 lines) and agent-pairing/delivery.md
claimed_by: cc1-9f320372:0e6bbba08c1a7de6
claimed_role: interactive
claimed_session: 89c13ab7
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

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
