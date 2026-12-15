---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-395478 (review of PR 459, a defect that predates it)
related: [T20261214-395478]
description: two refresh-env waiters can both break a dead holder's lock, and the later one removes the live lock of the first
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-339983: refresh-env can let two runs hold the lock

## Problem

- In `re-lock` (`1password-env-setup/scripts/refresh-env.sh`), two waiters can read the same dead pid and both take the `rm -rf "$lock"` branch.
- If one retakes the lock between the other's `kill -0` and its `rm -rf`, the late `rm -rf` removes a live lock and both runs refresh at once.
- Effect: two `op inject` calls (so possibly two unlock prompts), and the hash files of one run can end up beside the `.env` of the other, which the next run sees as stale.
- Read from the code, not reproduced.
- Done: a test drives that interleaving and only one run holds the lock.
