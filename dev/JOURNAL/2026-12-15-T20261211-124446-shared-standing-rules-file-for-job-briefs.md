---
status: Done
scheduled: 2026-12-07
estimation: 1
source: gap analysis of T20261021-337802 (problem 3)
related: [T20261021-337802]
description: one standing-rules file that job prompts reference instead of re-pasting each rule
claimed_by:
claimed_role:
claimed_takeover_from:
claimed_session:
---

# T20261211-124446: Shared standing-rules file for job briefs

## TLDR

- Add `agent-pairing/standing-rules.md`, one numbered file of fixed safety rules every job follows.
- Briefs point at it with one line; the persona pointer ships as a separate owner-approved PR.
- `tests/standing_rules.bats` keeps the file short and in step with the persona.

## Problem

- **Type**: feature
- Problem 3 of T20261021-337802: subagents start blank, and the dispatcher re-pastes the same rules (secrets, no `--admin`, delete ban, commit trailer, machine load) into every brief.
- Verified on main: `agent-pairing/assets/ccxp-agent.md` "Writing a job prompt" lists these as per-prompt lines; no shared file exists (`grep -ri "standing-rules"` finds nothing under `agent-pairing/`).

## Context

- Persona `agent-pairing/assets/ccxp-agent.md` "Writing a job prompt" (lines 71-89) lists the rules per prompt (verified).
- The delete-ban line sits in the persona's "Deleting things" (line 186) and machine load at line 163 (verified).

## Plan

- Add `agent-pairing/standing-rules.md` holding the repo-independent rules, short and numbered.
- The job-prompt section tells the dispatcher to add one line: "Read <abs path> and follow it", and keeps only per-job limits inline.
- Keep the owner's decision log (`ledger.sh decision`) as the source for owner rules; the file holds only fixed safety rules.

## Alternatives rejected

- Generate the rules with a script like `job-gates.sh`: rejected, a plain file is simpler and a job can read it directly.
- Put the rules only in the persona: rejected, subagents never see the persona.

## Test plan

- [x] `bats tests/standing_rules.bats` passes (line cap, numbering, safety keywords, persona parity).
- [x] `bats tests/` passes in full (ran in the PR 295 CI).

## Done criteria

- The file exists and the persona references it: `agent-pairing/assets/ccxp-agent.md`.
- A bats check fails when the persona and the file list a rule the other lacks (or the file stays under a stated line cap).
- Mapping: file exists at `agent-pairing/standing-rules.md` (`tests/standing_rules.bats` test 1).
- Mapping: persona and file stay in step (`tests/standing_rules.bats` tests 4-6); the persona pointer itself is a separate PR left open for the owner (persona is off limits for the autopilot merge).

## Root cause

- Subagents start blank and no shared file existed, so each brief re-pasted the rules (`agent-pairing/assets/ccxp-agent.md:71-89`, verified on main).

## Repo file references

| File | Change |
|------|--------|
| `agent-pairing/standing-rules.md` | new |
| `tests/standing_rules.bats` | new |
| `agent-pairing/job-prompt.md` | doc pointer |

## Closed (2026-12-15)

- Shipped in PR #295: `agent-pairing/standing-rules.md` (9 numbered fixed safety rules), `tests/standing_rules.bats` (line cap, numbering, safety keywords, persona parity, pointer checks) and a pointer in `agent-pairing/job-prompt.md`.
- Persona pointer shipped in PR #296 (merged by the owner's approval on 2026-12-14); persona line 82 now reads "Read `<plugin-dir>/agent-pairing/standing-rules.md` and follow it."
- Done criteria met:
  - file exists: `agent-pairing/standing-rules.md`, `tests/standing_rules.bats` test 1;
  - persona and file in step: `tests/standing_rules.bats` tests 4-8, 8/8 ok when re-run on main on 2026-12-15.
- Closing steps: stale claim reclaimed in PR #525 (the earlier holder's clone no longer existed), then this journal move.
- External or unverified: none. Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class close PR (code landed earlier in PR #295)
- Verification (`ccxp-skills:verification-before-completion`): yes, bats re-run on main plus the persona pointer grep before the close
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, clean bill on PR #525
