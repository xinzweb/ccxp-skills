---
status: Done
estimation: 2
description: A claim or release PR merges without a review agent when a script proves it changes only claim fields
source: owner decision, 2027-01-01
type: feature
claimed_by:
claimed_role:
claimed_session:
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

- [x] Tests for each case the proof refuses
- [x] Tried against at least 20 real merged claim or release PRs; count and saving recorded
- [x] Skills, README, glossary and guidelines say it once

## Closed (2027-01-01)

### What shipped

- `claim-takeover.sh --proof`: one commit, one task file of mode 100644, only claim fields, status and dates, this clone's own claim or release.
- `review-state.sh --verdict` answers `proven <sha>`; `merge.sh` accepts it, pinned, never `--auto`, with at least one successful check and none unfinished.
- The release direction had no diff proof before; it now has the same one as the claim.

### Replay over this repo's history

Each PR was proven as it stood when open (default branch at the commit it was cut from, claimant = the clone that wrote it). 176 merged PRs named as a claim or release: 134 pass (132 claims, 2 releases), 42 get the usual review.

| PRs | Why not |
|----:|---------|
| 16 | carried code or docs too: work PRs, not claim PRs |
| 11 | filed a new task file in the same PR |
| 8 | took a claim over |
| 2 | claimed one task and released another |
| 2 | design PRs of several commits |
| 3 | other: a close (move to JOURNAL), other `dev/` files |

### Saving (estimate)

- In the measured repo: 134/176 of the 156 reviewed claim or release PRs is about 119 a week, or about 8 million tokens at 67,000 each, if its PRs have the shapes seen here.
- Check: the review of this task's own filing PR used 66,840 tokens.
- No saving where a task-file PR runs no check at all: such a head keeps its review.

### Release notes

- `/pr address` no longer starts a review agent for a PR that only claims or releases one task. All checks must still be green.
- Anything else gets the usual review: a second file, a new task file, a takeover, someone else's claim, more than one commit.
- `CCXP_CLAIM_PROOF=0` turns this off.
- A repo with a `pr-approve.yml` approval workflow: its bot now approves such a PR on the proof.

## Skills invoked

- `/task new` (filed and claimed by hand along its steps), `/pr address` (steps followed with its scripts).
