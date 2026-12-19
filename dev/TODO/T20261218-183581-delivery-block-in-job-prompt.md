---
status: In Progress
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: DELIVERY block in the job prompt and its parser
claimed_by: cc1-9f320372:0e6bbba08c1a7de6
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261218-183581: DELIVERY block in the job prompt and its parser

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S2.
- Require a fixed `DELIVERY` tail in every job report and parse it in `verify-delivery.sh`.
- Fields: `prs:`, `merge-shas:`, `files:`, `commands:`, `tests:` (command plus counts), `leftovers:` (clones, branches, open PRs, claims, ledger), `unknown:`; `key: value` lines, `UNKNOWN` allowed. Listed in `agent-pairing/job-prompt.md` and `autopilot/dispatch-prompt.md`.
- Parser in `verify-delivery.sh` in the style of `ap-classify` (`autopilot/scripts/autopilot-state.sh:1241+`).
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/verify_delivery.bats`: a report fixture with each field, one with `UNKNOWN`, one malformed (reported, never crashes).
- Prompt-file parity: `job-prompt.md` names every field the parser reads.

## Done criteria

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
