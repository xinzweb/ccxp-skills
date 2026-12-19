---
status: In Progress
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Duplicate-task and leftovers checks in verify-delivery.sh
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261218-225255: Duplicate-task and leftovers checks in verify-delivery.sh

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S6.
- Add the file-a-task and leftovers checks from design (a): the filed task file and queue line exist on `origin/main`, the id is unique against open tasks with the same title words (duplicate gap); `/tmp` clones and worktrees left behind; `git status --porcelain` clean in the shared clones the prompt names.
- Read-only; same untrusted-input rules as S1.
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/verify_delivery.bats`: duplicate title words flagged, a leftover `/tmp/job<n>-*` clone flagged, a dirty named shared clone flagged, a clean one verified.

## Done criteria

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
