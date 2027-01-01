---
status: Open
estimation: 1
source: field lessons, December 2026
type: bug
description: "The PR gate cannot read a task that the PR itself adds or claims and also closes"
---

# T20270101-188431: The PR gate cannot see a task that the PR itself closes

## Problem

- `_session/task_claim.sh` looks for the task on a PR's head in the TODO and parking folders only (`_tc_resolve_task_location_head`), so a task the same PR moves to `dev/JOURNAL/` is not found.
- Run on `main` (`a7296c0d`), the script sourced with a stubbed `_session_gh` whose head holds the task file only in `dev/JOURNAL/`:
  - A task that is new in the PR: `_tc_pr_owner` prints `unknown`, so `/pr address` defers our own PR.
  - The reader behind `claim-in-pr` (`_tc_pr_head_claim`) prints `unknown` too.
- By reading, not run: a PR that claims a free task and closes it therefore gets the verdict `free`, and the claim has to go in a PR of its own first.

Field lessons: l175 (adds and closes), l183 (claims and closes).

## Wanted

- Either our own PR that adds or claims a task and closes it is admitted, or `pr/verbs/address.md` and `drive/SKILL.md` say it must be two PRs.

## Test that is red today

- BATS: `pr-owner` for a PR whose own new task is only in `dev/JOURNAL/` on the head.
