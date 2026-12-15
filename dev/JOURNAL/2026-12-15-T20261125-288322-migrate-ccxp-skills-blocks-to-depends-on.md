---
status: Done
estimation: 1
depends_on: [T20261125-366351, T20261125-264487]
source: follow-up of T20261125-264487 (retire blocks); drive after the plugin release carrying it
related: T20261125-315142
description: Run todo-deps.sh migrate on ccxp-skills own dev/TODO and dev/PARKING once the release with the derived-dependants readers is installed
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261125-288322: Migrate ccxp-skills' own task files from `blocks:` to `depends_on`

## TLDR

- **Type**: chore
- **Problem**: three task files in this repo still carry the retired `blocks:` key.
- **Solution**: run `todo-deps.sh migrate --prune-missing` on `dev/TODO` and `dev/PARKING`.
- **Effect**: 7 task files change in frontmatter only; two dependencies recorded in `blocked-by:` become visible to the chain readers.

## Problem

- After the plugin release carrying T20261125-264487 (the owner releases separately): run `todo-deps.sh migrate --dry-run`, review, then `migrate` on this repo's `dev/TODO` and `dev/PARKING`; lint and bats green; one PR.
- Check `rg '^blocks:' dev/TODO dev/PARKING` is empty afterwards.
- Evidence (verified 2026-12-14, `main` at `61f4d896`): `grep -rn '^blocks:' dev/TODO dev/PARKING` finds three lines, in T20261012-949870, T20261012-383399 and T20261124-177980.

## Context

- Release precondition met: `git tag --contains 2ada4dd` (the commit that added `migrate`) lists tags from `ccxp-skills--v6.9.0`; 7.14.0 is installed, and its `todo_deps_migrate.py` is identical to `main`.
- The script says to wait for the gate step before migrating live files (`todo/scripts/todo_deps_migrate.py:6`); that step, T20261211-351336, is Done.
- `migrate` has no per-pass switch, so besides `blocks:` it also moves `needs:` and the plain `blocked-by:` key into `depends_on` (`todo_deps_migrate.py`, passes three and four).

## Solution

- Run `todo-deps.sh migrate --prune-missing --dir dev/TODO --dir dev/PARKING` and commit what it writes.
- Dry run plus a run on a scratch copy of `dev/` (verified 2026-12-14):
  - `blocks:`: two relations added to `depends_on` (383399 to 278418, 949870 to 383399).
  - `blocks:`: one line pruned, T20261124-177980 `blocks: [T20261124-112157]`; its target is Done and has no open task file (`dev/JOURNAL/2026-12-11-T20261124-112157-drive-and-autopilot-work-first-open-leaf.md`).
  - `needs: [owner-decision]` to `depends_on` in T20261211-147747, 286460 and 419771.
  - `blocked-by:` to `depends_on` in T20261012-949870, 383399 and 278418.
    - 383399 and 278418 duplicate what `blocks:` already says, so they de-duplicate; 949870 points at T20261012-109735, which is Done (journal only), and readers omit ids with no open file.
    - Visible effect (scratch copy): `todo-deps.sh leaf` for 383399 and 278418 returns 949870 instead of themselves, and `tree` gains two lines, so auto-pick works 949870 first; the first pick is unchanged (949870 already leads), and the two tasks drop out of the full `todo-next.sh` listing as separate entries.
  - T20261001-319589 `blocked-by: none (...)` is free text: left as is.
- T20261124-177980 carries another claim (`task_claim.sh reclaimable`: `reclaimable`); only its `blocks:` line is removed, the claim fields stay. The implementation PR lands right after this one and rebases if that file moved.
- Alternatives rejected:
  - Run without `--prune-missing`: keeps the line on T20261124-177980, so the empty-`blocks:` check fails.
  - Add `--dir dev/JOURNAL` so the Done target takes the relation: rewrites closed records for a dependency that no longer gates anything.
  - Hand-edit only the three `blocks:` lines: skips the reviewed tool and leaves the same relations split over three keys.

## Test plan

- [x] `todo-deps.sh migrate --prune-missing` re-run after the change converts nothing (idempotent): `SUMMARY files-with-blocks=0 ... needs moved=0 ... blocked-by-key moved=0 kept=1` (the free-text T20261001-319589 line).
- [x] `todo-deps.sh external` output is the same before and after (gating of external conditions unchanged): identical, 4 lines.
- [x] `todo-next.sh --skip-gated`, default output and `--ids`: identical before and after. Walk `--skip-gated --nth 1..35`: 31 entries before, 29 after; the only difference is that 383399 (#26) and 278418 (#27) no longer appear as separate entries, because both now resolve to the already listed leaf 949870.
- [x] `todo-deps.sh leaf` and `tree` before and after: `leaf` changes only for 383399 and 278418 (now 949870); `tree` gains exactly `278418 <- 383399` and `383399 <- 949870`.
- [x] `lint_tasks.py --all` passes (41 task files, 11 warnings, down from 16 on the base); `lint-docs.sh` on the 7 edited files: 0 errors. New warning accepted: 949870 now lists the Done T20261012-109735 in `depends_on` (lint says drop it; dropping would lose the recorded relation).
- [x] `bats tests/todo-deps.bats tests/todo-next.bats tests/autopilot_state.bats` green: 250 ok, 0 not ok (they guard the scripts, not the data).

## Done criteria

- [x] `grep -rn '^blocks:' dev/TODO dev/PARKING` is empty (`rg '^blocks:'` and `grep`: exit 1, no output).
- [x] No relation is lost apart from the one to a Done task (T20261124-112157): the `migrate` report in the implementation PR lists each change (3 `blocks:`, 3 `needs:`, 3 `blocked-by:` conversions).
- [x] Lint and bats green (the lint and bats test-plan items; bats guards the scripts, the `grep` above guards the data).

## Closed (2026-12-15)

- Shipped in PR #467 (design in PR #466, claim in PR #465): `todo-deps.sh migrate --prune-missing` run on `dev/TODO` and `dev/PARKING`; 7 task files changed, frontmatter only.
  - `blocks:` (3 lines): 2 relations moved into `depends_on`, 1 pruned (T20261124-177980 to T20261124-112157, target Done).
  - `needs: [owner-decision]` (3 files) and plain `blocked-by:` (3 files) moved into `depends_on` in the same run.
- Met: `grep -rn '^blocks:' dev/TODO dev/PARKING` empty; re-run converts nothing; lint conforms (41 files, 11 warnings, down from 16); bats `todo-deps`, `todo-next`, `autopilot_state` 250 ok.
- Effect: `todo-deps.sh leaf` for T20261012-383399 and T20261012-278418 now returns T20261012-949870; external gating and the `todo-next.sh` first pick are unchanged.
- Left as is: free-text `blocked-by:` in T20261001-319589 (not a `blocks:` line).
- Accepted lint note: T20261012-949870 lists the Done T20261012-109735 in `depends_on`.
- Follow-ups filed: none. The sibling T20261125-315142 (synxdb-build-pipeline) stays queued.
- Quality probe: not run (docs-class change).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class change
- Verification (`ccxp-skills:verification-before-completion`): evidence gathered directly (before/after reader output, lint, bats), skill not invoked
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no; three design-review rounds answered by fixes and one pushback comment on PR #466
