---
status: In Progress
estimation: 1
source: job 1409, found in released 10.0.0 by the previous job (2026-12-20)
description: _gh/fresh-base.sh still defaults to the deleted _gh/git.sh forwarder; default to bare git and guard against such defaults
type: bug
related: T20261215-624512
claimed_by: cc1-9f320372:41e47c5638342457
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-827854: `_gh/fresh-base.sh` defaults to the deleted `_gh/git.sh` forwarder

## Problem

- **Type**: bug
- `_gh/fresh-base.sh:34` runs `bash "$_FB_DIR/git.sh"` when `FRESH_BASE_GIT` is unset; `_gh/git.sh` was removed in T20261215-624512, so `/drive`'s pre-push freshness check fails unless callers set `FRESH_BASE_GIT=git`. Present in released 10.0.0.
- `tests/fresh_base.bats` always sets `FRESH_BASE_GIT=git` in `setup()`, so the default path is never run.
- `tests/gh_bare_calls.bats` only greps for `_gh/(gh|git).sh` and `_gh/shims`, so a same-directory `git.sh` / `gh.sh` default (as here, and the stale comment in `_gh/ci-triage.sh:31`) slips through.

## Done when

- Default is bare `git`; a bats test runs `fresh-base.sh` without `FRESH_BASE_GIT` set.
- The whole repo (scripts, hooks, SKILL.md, verbs, docs, tests) holds no other default, fallback or variable pointing at `_gh/gh.sh`, `_gh/git.sh` or `_gh/shims`.
- `tests/gh_bare_calls.bats` catches sibling-style references.
- PATCH or MINOR; no version bump, tag or release.
