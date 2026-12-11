---
status: Done
estimation: 1
source: "T20260901-121577 (synxdb-build-pipeline), via a 2026-10-26 triage"
description: "warn-only lint nudge for over-long task frontmatter field values"
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261026-542905: lint_tasks.py nudge for over-long frontmatter field values

## Problem

- **Type**: chore
- Convention (one short line per frontmatter field) was documented in synxdb-build-pipeline `dev/pre-commit-checklist.md` by T20260901-121577.
- That task did NOT ship a lint nudge: the frontmatter lint lives here, in `repo-conventions/scripts/lint_tasks.py`.
- Long values (paragraph-length `source`/`related`/`status`) are what trigger YAML truncation and parse bugs.
- Done looks like: a warn-only (non-blocking) nudge when a field value exceeds ~200 chars, plus a test; priority low.

## TLDR

- **Type**: chore (code).
- Add `warn_long_values` to `repo-conventions/scripts/lint_tasks.py`: warn when a frontmatter value exceeds 200 chars.
- Warn-only: wired into `warnings_for`, so the exit code never changes.
- Also fixes `type: feat` to `feature` in T20261123-136500 (the only pre-existing `--all` failure).

## Context

- Warnings channel already exists: `warnings_for` (`lint_tasks.py` ~L445) feeds the `⚠️` output in `main` and never touches the exit code.
- Long scalars are the known cause of YAML truncation/parse bugs (source: T20260901-121577).

## Solution

- New `LONG_VALUE_LIMIT = 200` and `warn_long_values(ctx)` beside `warn_blocks` in `lint_tasks.py`; appended to `warnings_for`.
- Measured on the stringified value (`_text`), every top-level key.
- Alternatives rejected:
  - Hard failure: would turn CI red on any existing long value; the task asks for non-blocking.
  - Per-key limits: over-engineered for a nudge; one threshold is enough.

## Test plan

- [x] `test_long_value_warns_but_passes` in `repo-conventions/scripts/test_lint_tasks.py`: 201 chars warns, 200 does not, `main(--all)` exit 0.
- [x] `python3 repo-conventions/scripts/lint_tasks.py --all .` before/after: no new warnings, exit unchanged apart from the `feat` fix.

## Done criteria

- [x] Warn at >200 chars: `repo-conventions/scripts/lint_tasks.py:warn_long_values`, test `test_long_value_warns_but_passes`.
- [x] Never blocks CI: same test asserts `main(["--all", root]) == 0`.
- [x] Existing files unaffected: `--all` output identical before/after (23 warnings both).

## Closed (2026-12-11)

- Shipped in PR #127: `warn_long_values` in `lint_tasks.py`, test, and `type: feature` fix in T20261123-136500.
- Quality regression (design_score): the design was written at close time (task was filed as a stub), so the score reflects the minimal one-pager, not a code regression.
- Follow-ups: none.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, not available to this unattended run; test written alongside the code.
- Verification (`superpowers:verification-before-completion`): no, checked by running the unittest suite and `lint_tasks.py --all` before/after.
- Systematic debugging (`superpowers:systematic-debugging`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #127 review comment
