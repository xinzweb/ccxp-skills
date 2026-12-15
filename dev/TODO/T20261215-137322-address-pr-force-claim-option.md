---
status: Design
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d249), relayed by bus note, 2026-12-15
related: [T20261215-363036, T20261109-745828, T20261214-375954]
type: feature
description: /address-pr <n> --force-claim - owner-typed takeover of a task claim through the normal claim PR, all other gates stay
claimed_by: cc1-9f320372:a63d8dd878f280a0
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261215-137322: `/address-pr <n> --force-claim`

## Problem

- **Type**: feature
- Relayed through the work session (owner's request in the work profile, d249). Owner, verbatim: "for /address-pr can we provide an option for \"force claim\"?"
- Today `/address-pr` stops at the entry gate (exit 21) when the PR's task is claimed by another claimant that `reclaimable` calls live; `claim-takeover.sh` refuses the same way. The owner has to hand-edit or wait out the window (see `T20261215-363036`).
- Suggested shape (from the work session, to confirm at `/iterate`):
  - Honoured only when the owner types it in an interactive session; never set by autopilot or an unattended job.
  - Takes over the task claim through the normal claim/takeover PR (the merge stays the lock); builds on `acquire --force` (`T20261109-745828`) and the trusted-claimant exception (`T20261214-375954`).
  - Records "claim forced by owner, previous holder <id>" in the PR body and in the task's Progress.
  - All other gates stay: independent review, required checks, no `--admin`.
- Done looks like: `/address-pr <n> --force-claim` merges a PR whose task a live-looking claimant holds, with the forced takeover recorded, and the flag is refused in autopilot and unattended runs.
- Needs: bats tests (flag refused when unattended, recorded in PR body and Progress, other gates unchanged) and docs in `address-pr/SKILL.md`.
