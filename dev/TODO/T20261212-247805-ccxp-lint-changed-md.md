---
status: Design
scheduled: 2026-12-14
estimation: 1
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: ccxp: script step 1.3b's changed-markdown lint guard
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-247805: ccxp: script step 1.3b's changed-markdown lint guard

## Problem

- **Type**: chore
- `ccxp/SKILL.md` 1.3b derives `$CHANGED_MD` from `git status --porcelain` (skips deletes, renames) and runs `lint-docs.sh` check-only; `ccxp/scripts/reclaim-sweep-pr.sh` repeats it with a pathspec. Extract `ccxp/scripts/lint-changed-md.sh [-- pathspec]`, call it from both, test with a temp repo (rename, delete, untracked, no md).
- Follow `skill-conventions` §9: script under `ccxp/scripts/`, bats cases in `tests/`, SKILL.md step shortened to one call, behaviour identical.

## Done criteria

- The script lands with bats cases and the SKILL.md prose is replaced by a call (verify: the new `tests/` file, `git diff` of `ccxp/SKILL.md`).
