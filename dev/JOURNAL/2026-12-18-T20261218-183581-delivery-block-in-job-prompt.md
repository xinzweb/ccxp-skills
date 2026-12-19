---
status: Done
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: DELIVERY block in the job prompt and its parser
claimed_by:
claimed_role:
claimed_session:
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

- [x] The code and tests above are merged through the normal gates.
- [x] The design task's matching done criteria are ticked or noted.

## Closed (2026-12-18)

- Shipped in the PR that carries this move: the DELIVERY block contract (`agent-pairing/job-prompt.md`, `autopilot/dispatch-prompt.md`), its parser in `agent-pairing/scripts/verify-delivery.sh` (`--require-delivery`) and 11 new cases in `tests/verify_delivery.bats` (36 in all): full block, `UNKNOWN`, malformed variants, missing block, last block wins, hostile value not echoed, classifier ignores the tail, prompt-file parity.
- Quality regression (max_fn_lines,file_loc): the DELIVERY parser lives in the one script that already holds the other checks (60 lines added); it is one linear key-by-key check, and splitting it into another file would scatter a single contract.
- The persona rule that makes the dispatcher run it is T20261218-111757.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (parity test red before the docs, then green)
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR and /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
