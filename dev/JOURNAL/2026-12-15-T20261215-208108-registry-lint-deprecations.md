---
status: Done
scheduled: 2026-12-14
estimation: 2
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: lint_deprecations.py checks the registry in CI; the Blocked by and needs: reader warnings gain the removal sentence
claimed_by:
claimed_role:
claimed_session:
---

# T20261215-208108: Registry lint for dev/DEPRECATIONS.md, plus removal wording in reader warnings

## TLDR

- **Type**: feature (code: one Python lint, CI step, tests)
- **Problem**: the registry in `dev/DEPRECATIONS.md` is only a table until something checks it; two reader warnings also lack the removal sentence the process promises (D3).
- **Solution**: `repo-conventions/scripts/lint_deprecations.py` wired into `repo-checks.yml`, with unit tests run by `tests.yml`; add the sentence to `warn_blocked_by` and `warn_needs`.

## Problem

- Design: `upgrades.md` sections 2, 3 and 8 and T20261215-206625 D2, D3, D8; nothing yet parses `dev/DEPRECATIONS.md` (`ls repo-conventions/scripts` has no such lint).
- `lint_tasks.py:426-433` (`warn_needs`) and `lint_tasks.py:437-443` (`warn_blocked_by`) warn without saying the thing is removed in the next major release.

## Solution

- `lint_deprecations.py --all [root]` (CI) and `--changed FILE...`; exit 1 on any finding, same CLI shape as `lint_task_aliases.py`.
- Checks: eight columns in order; `id` a unique slug; `kind` in `name|status-value|key|behaviour`; `since` is `next` or a version at or below `.claude-plugin/plugin.json`; `remove in` is a `X.0.0` or `next MAJOR`; `removal task` exists in `dev/TODO/` or `dev/PARKING/`.
- Skill check: an alias skill (description starts `Use when the user types /<name>: deprecated alias`) needs a `name` row whose `what` names `<name>`; a bare backticked token (no `/`, `.` or `_`, so `_task/deprecated.sh` is never a candidate) in a `name` row's `what` that matches no skill directory is reported.
- Too-early check, only for a row whose `remove in` is at or below the plugin version (otherwise every PR after a release would fail until the next tag): it needs at least one tag above `since` and below `remove in`; with no tags it is skipped and says so. The general check belongs to the release checklist (B).
- Reader warnings: append "; removed in the next major release" to the two messages; update their tests.
- Alternatives rejected: extending `lint_tasks.py` (it lints task frontmatter, a different file shape); a bats test only (no CI-wide check of real data); failing on `since: next` here (only the release checklist knows a release is being cut).

## Test plan

- [x] `test_lint_deprecations.py`: a good table passes; each check above has a failing fixture; `next` passes; a missing removal task fails; a parked removal task passes.
- [x] `lint_deprecations.py --all .` passes on the real registry; `test_lint_tasks.py` still passes with the new warning text.

## Done criteria

- [x] `lint_deprecations.py` exists with the checks listed, proven by `test_lint_deprecations.py`.
- [x] CI runs it: step in `.github/workflows/repo-checks.yml` and the test file in `.github/workflows/tests.yml`.
- [x] Both reader warnings carry the removal sentence, proven by `test_lint_tasks.py`.
- [x] `upgrades.md` section 10 names the lint (updated in the same PR).

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.

## Closed (2026-12-15)

- Shipped in **PR #537** (lint, 31 unit tests, CI job `deprecations-registry`, test step, removal sentence in both reader warnings); claim PR #536.
- Met: all Done criteria above (31 tests in `test_lint_deprecations.py`, 92 in `test_lint_tasks.py`, `lint_deprecations.py --all .` on the real registry, CI green including `bats`, `hud-ts` and `skill-quality`).
- Known gaps, from the independent review (non-blocking, not filed): the registry separator row is not validated (a missing one silently drops the first data row); a blank line in the middle of the table ends it silently; a pipe in a cell fails loudly as a 9-cell row.
- Follow-ups: none new; B (T20261215-215382) is next in the chain.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, red then green for the lint and for the reader warning sentence
- Verification (`ccxp-skills:verification-before-completion`): yes, mutation check on the real registry, ratchets, independent review
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, one clean bill, three non-blocking gaps recorded
