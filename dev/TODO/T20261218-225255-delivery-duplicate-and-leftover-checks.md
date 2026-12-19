---
status: Open
estimation: 2
depends_on: [T20261218-276338]
source: design T20261218-385153 (owner: "470, i like your suggestions", and "I like option B and the independent verifier from option C, and I want it only run during GREEN mode.", 2026-12-18)
description: Duplicate-task and leftovers checks in verify-delivery.sh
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
