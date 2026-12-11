---
estimation: 1
# estimation was "30m" (duration buckets retired, T20260924-232855)
status: Done
scheduled: 2026-12-07
source: Retro 2026-08-13
claimed_by:
claimed_role:
---

# T20260813-406012: `ccxp` Phase 0 sync silently switches away from a self-authored branch with an open, unmerged PR

## Description

**Category: process**

Discovered live during this retro. This session started on branch
`docs/2026-08-13-addendum-10` (per the session's initial git status) — a
previous ccxp tick had committed a standup addendum to this branch, pushed
it, and opened PR #2772, but the session ended before running `/address-pr`
on it. This session's Phase 0 (`sync-and-prune-branches.sh`) ran
`git checkout main && git pull --ff-only` without ever checking whether the
branch it was leaving behind had unmerged, pushed work — it just moved on and
started fresh standup ticks against `main` at its current tip.

The result: PR #2772 sat open and undrained through 10+ subsequent standup
ticks (Addenda continued numbering from where that branch's HEAD was, not
noticing the divergence), and this retro's own report initially cited
"Addendum 10" as if it were part of the standup record on `main` when it was
actually stranded on an unmerged branch — caught only because an independent
review agent flagged the daily-summary file on disk didn't contain it.

**Definition of done**: `sync-and-prune-branches.sh` (or a new Phase 0 step)
checks, before switching off the starting branch: does the current branch
have commits not on `main`, and if so, is there an open PR for it? If yes,
either drain it via `/address-pr` before proceeding, or at minimum surface it
loudly in the tick's output so it isn't silently left behind. This is
distinct from the existing "uncommitted changes" check in `dev/guidelines.md`
— this is about **committed-and-pushed-but-unmerged** work on a branch about
to be abandoned.

## TLDR

- Phase 0 left a branch with an open, unmerged PR without a word; PR #2772 sat undrained for 10+ ticks.
- Fix: `sync-and-prune-branches.sh` warns loudly before `git checkout main`, naming the open PR and `/address-pr <n>`.
- Warn, not abort: cron ticks must keep running; surfacing in tick output is the minimum the task asks for.

## Problem

- Reproduction (verified on main 284fff7): `ccxp/scripts/sync-and-prune-branches.sh` ran `git fetch`, `git checkout main`, `git pull` with no look at the starting branch.
- The new worktree self-isolation (PRs #108/#110) covers /drive, /address-pr, /land, /stage, /claim, /ipm; it does not touch this script (verified: no branch check anywhere in it).

## Solution

- Before `git checkout main`: if the current branch is not main and `git cherry origin/main HEAD` shows `+` commits, look up an open PR with `gh pr list --head` (best effort) and print `Phase 0: WARNING ...` with the PR and `/address-pr <n>`; for unpushed commits with no PR print a stranded-work warning.
- `git cherry` is patch-id aware, so rebase-merged branches are not flagged.
- Alternatives rejected: auto-running /address-pr inside the script (a bash script cannot dispatch a skill; and the sync must stay fast and non-mutating); aborting the sync (would stall cron ticks).
- Root cause: introduced with the script's original sync-then-prune design; an oversight (only the uncommitted-changes case was considered).

## Context

- Phase 0 is documented at `ccxp/SKILL.md` (Phase 0: Sync); it calls the script once per tick.
- `dev/guidelines.md` only covers uncommitted changes, not committed-and-pushed-but-unmerged work.

## Root cause

- `ccxp/scripts/sync-and-prune-branches.sh` step 1 (`git checkout main`) never inspects the branch being left; no `git cherry`/PR lookup existed at 284fff7 (verified by reading the file).
- Introduced with the script's original design; an oversight, since only the dirty-tree case was considered.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `ccxp/scripts/sync-and-prune-branches.sh` | step 1a | new guard before `git checkout main` |
| `ccxp/SKILL.md` | Phase 0 bullets | documents the warning |
| `tests/sync_and_prune_branches.bats` | tests 15-20 | regression tests |

## Done criteria

- [x] Open-PR branch warns and names `/address-pr`: `tests/sync_and_prune_branches.bats` test 15
- [x] Unpushed no-PR branch warns: `tests/sync_and_prune_branches.bats` test 16
- [x] Starting on main unchanged: `tests/sync_and_prune_branches.bats` test 17
- [x] Rebase-merged branch not flagged: `tests/sync_and_prune_branches.bats` tests 18-19
- [x] Behaviour documented: `ccxp/SKILL.md` Phase 0 bullet

## Test plan

- [x] Given the starting branch has an open PR with no unmerged commits beyond
      what's already in the PR, Phase 0 either drains it or reports it explicitly
- [x] Given the starting branch is `main` already (the normal case), no change
      in behavior
- [x] A repeat of this scenario (branch left behind mid-PR) surfaces within one
      tick instead of silently persisting across many

## Closed (2026-12-11)

- Shipped in PR #129 (autopilot cycle job 911); CI evidence on the PR.
- Met: all Done criteria above (tests 15-20 in `tests/sync_and_prune_branches.bats`).
- Quality regression (file_loc): +127 lines is the four new regression tests plus the guard block; no dead or duplicated code.
- Follow-ups: none.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — implemented then tested in one pass; tests written alongside
- Verification (`superpowers:verification-before-completion`): yes — bats run before PR
- Systematic debugging (`superpowers:systematic-debugging`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #129 review thread
