---
status: In Progress
scheduled: 2026-12-07
estimation: 1
source: gap analysis of T20261021-337802 (problem 3)
related: [T20261021-337802]
description: one standing-rules file that job prompts reference instead of re-pasting each rule
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-124446: Shared standing-rules file for job briefs

## Problem

- **Type**: feature
- Problem 3 of T20261021-337802: subagents start blank, and the dispatcher re-pastes the same rules (secrets, no `--admin`, delete ban, commit trailer, machine load) into every brief.
- Verified on main: `agent-pairing/assets/ccxp-agent.md` "Writing a job prompt" lists these as per-prompt lines; no shared file exists (`grep -ri "standing-rules"` finds nothing under `agent-pairing/`).

## Plan

- Add `agent-pairing/standing-rules.md` holding the repo-independent rules, short and numbered.
- The job-prompt section tells the dispatcher to add one line: "Read <abs path> and follow it", and keeps only per-job limits inline.
- Keep the owner's decision log (`ledger.sh decision`) as the source for owner rules; the file holds only fixed safety rules.

## Done criteria

- The file exists and the persona references it: `agent-pairing/assets/ccxp-agent.md`.
- A bats check fails when the persona and the file list a rule the other lacks (or the file stays under a stated line cap).
