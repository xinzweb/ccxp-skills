---
status: Done
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Autopilot verifies each cycle before record
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-257146: Autopilot verifies each cycle before `record`

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S4.
- In `autopilot/SKILL.md` (record step, `:113-115`) and the state script: a `MERGED:`/`ADVANCED:` line counts only when `verify-delivery.sh` passes; a failed check records `stalled` with the reason, never `merged` (owner Q4: from the first stage).
- Keeps `merged_count` and the daily cap honest (`ap-cap`, `ap-record` in `autopilot/scripts/autopilot-state.sh`).
- No claim PR left open after a cycle is part of the check.
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/` BATS for the state script: a verified `MERGED:` records `merged`; a failing verification records `stalled`; an unverifiable line is not upgraded.

## Done criteria

- [x] The code and tests above are merged through the normal gates (`autopilot/scripts/autopilot-state.sh` `ap-verify`; `tests/autopilot_verify.bats`, 11 cases).
- [x] The design task's matching done criteria are noted below (the design task is claimed by another session, so its file is not edited here).

## Closed (2026-12-18)

- Shipped in the implementation PR of this task (see the journal commit); design PR skipped: the design was approved by the owner in T20261218-385153 (`## Decision`, Q4).
- `autopilot-state.sh verify <report> [--clone <dir>]` runs `agent-pairing/scripts/verify-delivery.sh --expect-merged` on each `MERGED:` line and rewrites a failed one to `NEEDS-ATTENTION: T<id> — delivery check failed: <why>`, an unverifiable one to `… delivery not verified: <why>`; a claim PR left open fails a `MERGED:` or `ADVANCED:` line. `autopilot/SKILL.md` Phase 4 runs it before `classify`, `plan` and `record`, so `merged_count` and the daily cap count only verified merges.
- Design task criteria noted: S4 (autopilot verify-before-`record`, Q4) is met; Test plan (BATS) in `tests/autopilot_verify.bats`: verified MERGED records merged, failing check is stalled, unverifiable line is not upgraded.
- Not done here (other sub-tasks): the persona rule (S3, merged), verifier subagent (S5), leftovers checks (S6).
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe counts the whole touched files, and `autopilot-state.sh` is a large existing file (about 1.6k lines, 30 pre-existing shellcheck findings, unchanged by this diff) plus a new test file; the new `ap-verify` function is about 50 lines.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; tests written red first, then `ap-verify`.
- Verification (`ccxp-skills:verification-before-completion`): yes, 292 BATS cases green, doc-impact and lint clean.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): per PR review.
