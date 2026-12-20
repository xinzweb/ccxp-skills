---
status: Done
estimation: 1
source: job 1409, found in released 10.0.0 by the previous job (2026-12-20)
description: _gh/fresh-base.sh still defaults to the deleted _gh/git.sh forwarder; default to bare git and guard against such defaults
type: bug
related: T20261215-624512
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-20)

- Shipped in PR #789: `_gh/fresh-base.sh` defaults to bare `git`; stale `_gh/ci-triage.sh` comment fixed.
- Tests: `tests/fresh_base.bats` (two tests with `FRESH_BASE_GIT` unset), `tests/gh_bare_calls.bats` (two guards: no bare `gh.sh` / `git.sh` name, no non-bare gh/git variable default). Red before the fix, green after; a mutation with a script-path default fails the guard.
- Repo-wide grep found no other default, fallback or variable pointing at `_gh/gh.sh`, `_gh/git.sh` or `_gh/shims`.
- Quality regression (max_fn_lines,file_loc): the probe counts the whole touched test files and the added bats tests and guard helpers; production code shrank (`fresh-base-git` is one line).
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written red first (docs say Phase 3.0 code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no findings to answer
