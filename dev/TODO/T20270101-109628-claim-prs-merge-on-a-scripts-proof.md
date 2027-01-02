---
status: In Progress
estimation: 2
description: A claim or release PR merges without a review agent when a script proves it changes only claim fields
source: owner decision, 2027-01-01
type: feature
claimed_by: cc1-9f320372:128d6677633222a3
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20270101-109628: claim and release PRs merge on a script's proof

## TLDR

- **Type**: feature
- **Problem**: about a third of merged PRs only claim or release a task, yet almost every one gets a review agent
- **Solution**: the existing claim verifier (`address-pr/scripts/claim-takeover.sh`) proves such a PR from its diff, and `merge.sh` accepts that proof in place of a review

## Problem

- Measured in one repo over 7 days: 440 merged PRs, 158 only claim or release a task, 156 of them had a review agent.
- One measured review cost about 67,000 tokens.
- `merge.sh` asks a clean review of every PR; the "status-only tier" the skills name is in no script.

## Solution

- A new mode of `claim-takeover.sh`, for the claim and the release direction.
- Everything else stays: checks green on the exact head, ownership and hold rules, author rule, rebase merge.
- One off switch: `CCXP_CLAIM_PROOF=0`.

## Done criteria

- [ ] Tests for each case the proof refuses
- [ ] Tried against at least 20 real merged claim or release PRs; count and saving recorded
- [ ] Skills, README, glossary and guidelines say it once
