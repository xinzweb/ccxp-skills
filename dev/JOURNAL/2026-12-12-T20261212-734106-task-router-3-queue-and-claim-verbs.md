---
status: Done
estimation: 1
type: feature
depends_on: [T20261212-134335]
source: design T20261212-346021 (PR #334), sub-task 3
related: T20261212-346021
description: task router 3/7: top, bottom, stage, claim, release verbs
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-734106: task router 3/7: top, bottom, stage, claim, release verbs

## TLDR

- **Type**: feature
- **Problem**: `top`, `bottom`, `stage` and `claim` were four separate top-level skills (30.9 KB of SKILL.md bodies) for one task family.
- **Solution**: the bodies move to `task/verbs/{top,bottom,stage,claim}.md`, `release` is split out of `claim` into `task/verbs/release.md`, and the four old skills become thin deprecated aliases (`/claim release` forwards to `release`).

## Problem

- Parent design T20261212-346021 (PR #334), "Proposed sub-tasks" item 3; sub-tasks 1 and 2 (router core, `_task/deprecated.sh`, list/next/sweep/hub) are merged.
- Evidence: `wc -c top/SKILL.md bottom/SKILL.md stage/SKILL.md claim/SKILL.md` gave 8181, 4393, 7404 and 10916 bytes before the change (verified).

## Context

- Alias recipe: `_task/README.md`; router pattern: `task/SKILL.md`, `task/verbs/new.md`.
- Scripts stay in `top/scripts/`, `bottom/scripts/`, `stage/scripts/` (design section 2: scripts move only at 8.0); `claim` uses `_session/task_claim.sh`.

## Solution

- `git mv` each body to `task/verbs/<verb>.md`, drop the frontmatter, rename slash names to `/task <verb>`; no behavior change.
- `claim.md` keeps claim, `--force` (unchanged, manual-only) and `status`; the single-claim release section becomes `release.md`, which points at `claim.md` for the shared guards and PR plumbing.
- Aliases: `top`, `bottom`, `stage` forward to the same-named verb; `claim` forwards to `release` when the first word is `release`, else to `claim`.
- Alias `SKILL.md` for `top`, `bottom`, `stage` names its script (`scripts/<verb>.sh`) so the unreferenced-script coverage check still passes.
- Alternatives rejected: keep `release` inside `claim.md` (design Q2 made it its own verb); move the scripts now (40 files hard-code the paths).

## Test plan

- [x] `bats tests/task_router.bats tests/self_isolate.bats tests/task_claim.bats tests/skill_ask_hook.bats tests/readme_skill_count.bats tests/single_skill_rules.bats tests/skill_script_contract.bats tests/queue_op.bats` all green (verified locally).
- [x] `skill_score.py --check` and `--coverage-check` pass; `_docs/lint-docs.sh` on the touched files reports 0 errors (verified locally).

## Done criteria

- [x] The five verb files exist and the router table lists them: `tests/task_router.bats` "task router lists top/bottom/stage/claim/release with existing verb files".
- [x] Aliases forward with the exact notice, `/claim release` prints `use /task release`: `tests/task_router.bats` "top/bottom/stage aliases forward ..." and "claim alias forwards ...".
- [x] Scripts and `task_claim.sh` calls untouched: `tests/task_router.bats` "moved queue and claim verbs keep their script paths ..."; the `--force` guard test in `tests/task_claim.bats` allows the new verb files.
- [x] Self-isolation text still present on the write paths: `tests/self_isolate.bats` "land, stage, claim, release and ipm call the helper on their write path".

## Closed (2026-12-12)

- Shipped in the implementation PR for this task (top, bottom, stage, claim, release verbs and four aliases).
- Follow-ups: none; call-site migration is sub-task 5 of the parent.

## Skills invoked

- `/skill-conventions`, `/drive`, `/address-pr`; TDD: tests written with the change (bats).
