---
status: Done
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Duplicate-task and leftovers checks in verify-delivery.sh
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-225255: Duplicate-task and leftovers checks in verify-delivery.sh

## TLDR

- **Type**: feature
- **Problem**: `verify-delivery.sh` (S1) checks PRs, shas, claims and the job's own clones, but not the file-a-task gap (task filed, never queued, or a duplicate of an open task) nor stray writes in shared clones.
- **Solution**: add a `queue` check, a `duplicate` check, a `shared` check (`--shared-clone <dir>`, repeatable) and a stale-worktree-registration check; read-only, `unverified` for heuristics, `FAIL` for facts.
- Design source: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (check table row "File-a-task" and "Research / read-only"); this is S6, the last sub-task.

## Problem

- **Type**: feature
- Evidence (verified 2026-12-19): `agent-pairing/scripts/verify-delivery.sh` on `main` has `vd-check-task` that only says "still open in dev/TODO" for a filed task (`vd-check-task`, the `tf` branch) and no check of `git status --porcelain`.
- Impact: two jobs once fixed the same root cause under duplicate tasks (design Problem section); a research job can leave stray writes in a shared clone and be relayed as done.

## Context

- Same untrusted-input rules as S1: ids only by strict pattern, nothing in the report executed or echoed; the dispatcher passes `--shared-clone` from the job prompt, never from the report.
- GREEN-only applies to the verifier subagent (S5), not to these script checks.
- No version bump, no release, no tag.

## Solution

- `vd-check-queue`: `git show origin/main:dev/TODO/queue.md` holds `[<id>]`: verified, else `unverified`.
- `vd-check-duplicate`: file-name words (3+ letters, filler dropped) of the task against every other open task; 3 or more shared and 75% of the shorter title: `unverified` naming the ids (heuristic, a person decides).
- `vd-check-shared`: `git status --porcelain` per `--shared-clone`; any output `FAIL` (count only), unreadable `unverified`.
- `vd-check-clones` also reads `git worktree list --porcelain` of `--clone` for registrations under `<tmp-root>/job<n>-*` whose directory is gone.
- Alternatives rejected:
  - Duplicate as `FAIL`: the word match is a heuristic, a wrong `FAIL` sends a good job back.
  - Parsing shared-clone paths from the report: the report is untrusted, so the dispatcher passes them.

## Test plan (BATS)

- [x] `tests/verify_delivery.bats`: duplicate title words flagged, a leftover `/tmp/job<n>-*` clone flagged, a dirty named shared clone flagged, a clean one verified.
- [x] Queue line present or absent, unreadable queue, two shared words not a duplicate, stale worktree registration, non-git shared clone.

## Done criteria

- [x] The code and tests above are merged through the normal gates: `agent-pairing/scripts/verify-delivery.sh`, `tests/verify_delivery.bats` tests 39-46.
- [x] The design task's matching done criteria are ticked or noted: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` "Done criteria" (checks in (a) covered by `tests/verify_delivery.bats`).

## Repo file references

| File | Change |
|---|---|
| `agent-pairing/scripts/verify-delivery.sh` | `vd-check-queue`, `vd-check-duplicate`, `vd-check-shared`, worktree registrations in `vd-check-clones`, `--shared-clone` |
| `tests/verify_delivery.bats` | tests 39-46 |
| `agent-pairing/delivery.md`, `agent-pairing/task-per-job.md` | check table and call line |

## Root cause

- Not a bug: S1 shipped the ledger, PR, sha and claim checks first; the file-a-task and shared-clone rows of the design's check table were left for S6 (introduced as a planned split, T20261218-385153).

## Closed (2026-12-19)

- Shipped in PR #719 (code, tests, docs); claim PR #718.
- Met: queue, duplicate, shared-clone and stale-worktree checks in `agent-pairing/scripts/verify-delivery.sh`; `tests/verify_delivery.bats` tests 39-46; 157 related tests pass, CI green.
- Quality probe summary: 5 files, shellcheck clean.
- Quality regression (max_fn_lines,file_loc): the script grew by new check functions (about 100 lines) and the test file by 8 tests; each function is a small single check, the size is the feature itself.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes in effect, code-class; tests written alongside the code and run green
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no findings to fix, one non-blocking note
