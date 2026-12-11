---
status: Done
estimation: 1
related: T20260827-201400, T20260919-231319
source: Conversation 2026-10-26 (i211), found during the PR #436 migration of T20260813-406012
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261026-665838: Finish /migrate-task live push half

## TLDR

- **Type**: feature
- **Problem**: `migrate.sh` live mode was a stub (`return 8`), so step 6 of `/migrate-task` had to be done by hand.
- **Solution**: implement `mt-land-destination` — fresh ephemeral clone of the target's origin, branch, commit, push, `gh pr create`.

## Problem

- **Type**: feature
- `migrate-task/SKILL.md` lines 73-75 say the live push and PR-opening half (creating the destination task file and PR in the target repo) remains an unimplemented stub (`migrate.sh`, `return 8`).
- `migrate-task/scripts/migrate.sh:246` marks the stub; the design task's Solution #6 describes the intended behavior.
- Evidence: the [PR #436](https://github.com/Synx-Data-Labs/ccxp-skills/pull/436) migration of T20260813-406012 had to be done by hand because of this gap.
- Priority: low.

## Context

- Design source: the `/migrate-task` design task's Solution #6 (add to target first, remove from source second); the `--dry-run` preview already existed in `migrate-task/scripts/migrate.sh`.
- Step 7 (remove from source) stays with the caller after the destination PR merges, per SKILL.md step 8.

## Solution

- Extract `mt-stage-copy` (strip `target-repo:`/`target-path:`, identifier genericize/refuse) so `--dry-run` and live share one code path (`migrate-task/scripts/migrate.sh`).
- `mt-land-destination` reads only the target clone's `origin` URL, then works in `mktemp -d` clone, removed afterwards; the user's clones are never switched.
- Branch `t<id>-migrate-in`; re-check collision in the fresh clone; refuse if the branch exists on origin; run target `lint_tasks.py --changed` when present; queue insert; commit; push; `gh pr create`; print PR URL.
- Exit codes: 5 collision, 9 identifier refusal, 10 no origin or clone failed, 11 branch exists, 12 lint rejected, 13 push or PR failure.
- Alternatives rejected:
  - Using the local target clone via `_worktree/self-isolate.sh`: needs a shared object store and still touches the user's repo; a fresh clone is simpler and matches /drive Phase 1.5.
  - Also doing step 7 in the same call: not atomic across repos; add-then-remove after merge is the safe order.

## Test plan

- [x] Run `bats tests/migrate_task.bats` — all 37 pass.
- `tests/migrate_task.bats` live cases: bare-repo origin and a mocked `gh` on PATH; no network, no real repo.
- Covers success (branch pushed, file stripped, queue updated, local clones untouched), branch-exists, collision on origin, `gh` failure, no origin.

## Done criteria

- [x] Live mode pushes branch and opens PR (`tests/migrate_task.bats` live test 33).
- [x] Local clones untouched (same test, HEAD and status assertions).
- [x] Failure paths return distinct codes (`tests/migrate_task.bats` live 11/5/13/10 tests).
- [x] SKILL.md no longer calls the live half a stub (`migrate-task/SKILL.md` step 6 implementation note).

## Root cause

- Live half deliberately left a stub when the skill landed (`migrate-task/scripts/migrate.sh`, `return 8`, introduced with T20260827-201400); the dry-run path was the regression-check mechanism first. Verified by reading the file; archaeology SHA not retrieved.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `migrate-task/scripts/migrate.sh` | `mt-stage-copy`, `mt-land-destination`, `mt-land-in-clone` | shared staging and live landing |
| `migrate-task/SKILL.md` | step 6 implementation note | doc no longer says stub |
| `tests/migrate_task.bats` | live cases at end | fixtures with bare origin and mocked gh |

## Closed (2026-12-11)

- Shipped in PR #131; `bats tests/migrate_task.bats` 37/37 pass locally (live cases use a local bare origin and mocked gh).
- Quality regression (shellcheck_info,max_fn_lines,file_loc): new orchestration functions in an already-large script; the live landing is one long sequential function mirroring the git/gh steps.
- Unverified: a real cross-repo push (deliberately not run; no live migration as a test).
- No follow-up tasks filed.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — not available in this unattended run; tests written alongside the code
- Verification (`superpowers:verification-before-completion`): yes — bats run before PR
- Systematic debugging (`superpowers:systematic-debugging`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
