---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-246580 (review of PR 455, a defect that predates it)
related: [T20261214-246580]
description: a refresh-env killed during the lock mkdir leaves a lock with no pid file that is never broken
claimed_by:
claimed_role:
---

# T20261214-395478: refresh-env can leave a lock that is never broken

## TLDR

- **Type**: bug
- **Problem**: a `refresh-env` killed between the lock `mkdir` and the pid write leaves a lock that every later run treats as held.
- **Solution**: break a lock that has no pid once it is over a minute old, with `rmdir`; take the lock by writing the pid under noclobber, so a creator whose new directory is removed retries.

## Problem

- A TERM, INT or HUP that arrives while `re-lock` runs `mkdir` kills the run before `lock/pid` is written; no trap is set yet.
- Every later run that needs a refresh then exits 75 until someone removes `.env.refresh.lock` by hand.
- Reproduced 2026-12-14 on `0fc53230`, bash 3.2.57 and 5.3.9, with a `mkdir` stub that sends TERM after creating the directory:

```text
first run  -> Terminated: 15, rc=143, .env.refresh.lock left empty
next run   -> "another refresh holds .../.env.refresh.lock; try again shortly", rc=75
```

## Context

- The helper is copied into each adopting repo as `<repo>/refresh-env` and run by direnv, hooks and scripts, so one stuck lock stops all of them.
- SIGKILL, a crash or a full disk at the same point leave the same directory; no trap can cover those.

## Root cause

- `1password-env-setup/scripts/refresh-env.sh:170-178`: the stale-lock branch needs a non-empty pid (`[ -n "$p" ] && ! kill -0 "$p"`), so a lock without one is only ever waited on.
- `refresh-env.sh:179`: the pid is written after `mkdir` returns, so the two are not atomic.
- Introduced in `0bfb8fc0` (2026-11-07, the first version). Oversight: `:167-168` shows the window was known and narrowed (the PID lookup moved before `mkdir`), not closed.

## Solution

All in `re-lock`:

- A lock with no pid (file missing or empty) whose directory is over 1 minute old (`find -maxdepth 0 -mmin +1`) is broken.
  - A live creator writes its pid right after `mkdir`, so a minute is far past its window.
  - An empty `pid` file is removed first, testing and deleting in one command (`find "$lock/pid" -maxdepth 0 -size 0 -mmin +1 -delete`), so a new holder's fresh pid survives.
  - Then `rmdir`: the loop goes round at once only when it succeeds. A directory that holds anything else falls through to the bounded wait and exit 75.
- The pid write is part of taking the lock: `set -C` in a subshell, and on failure the loop goes round again.
  - A creator whose new directory was removed under it retries instead of reporting a held lock.
  - A second writer cannot overwrite the pid of the run that holds the lock.
- A run that arrives within that minute still exits 75, as today; a later one gets through.
- Out of scope: the dead-pid branch's `rm -rf` can race between two waiters (check, then remove). It predates this task and is unchanged.

Alternatives considered:

- A trap set before `mkdir`: rejected. It cannot tell whether the directory is ours, and SIGKILL still leaves the lock.
- Break after the waiter has seen no pid for some seconds: rejected. A caller with a short `REFRESH_ENV_LOCK_WAIT` would never break it.
- A pid file as the lock itself (`_session/lock.sh`): rejected. The helper is self-contained, and installed older copies use the directory.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `1password-env-setup/scripts/refresh-env.sh` | 165-180 | `re-lock` |
| `tests/1password_env_setup.bats` | 534-552, 873-883 | the lock tests; new ones go beside them |
| `1password-env-setup/SKILL.md` | the Safety bullet | state when a lock with no pid is broken |

## Test plan

- [x] A TERM during `mkdir` leaves a lock with no pid; once it is old, the next run refreshes and removes it (bash and `/bin/bash`).
- [x] A young lock with no pid is left alone: exit 75, lock still there.
- [x] An old lock with an empty pid file is broken.
- [x] An old lock with a live pid is left alone: exit 75.
- [x] An old lock that `rmdir` cannot remove (a stray file) still exits 75 after the lock wait.
- [x] The comment on the "looks up its own PID" test no longer says such a lock is never broken.
- [x] A lock directory removed right after `mkdir` is taken again.
- [x] A pid another run wrote into the new directory is not overwritten: exit 75.
- [x] `bats tests/1password_env_setup.bats` passes.

## Done criteria

- [x] A lock left with no pid no longer blocks later runs: test "refresh-env breaks an old lock that a TERM during mkdir left with no pid".
- [x] A lock another run is just creating is not broken: test "refresh-env leaves a young lock with no pid alone".
- [x] One holder per lock directory: test "refresh-env does not overwrite the pid another run wrote".

## Closed (2026-12-14)

- Shipped in PR #459 (`a4d6adcf`, `24e9939c`, `47d16518`); claim PR #457, design PR #458.
- Met: a lock left with no pid is broken once over a minute old, and writing the pid is part of taking the lock.
  - Five of the new tests failed on the old script; on `main` after the merge all 77 tests in `tests/1password_env_setup.bats` pass on macOS, and CI was green on the four bats shards (Linux).
- Added by the review of PR 459: a test that a fresh empty `pid` file in an old lock is kept.
- A run within the minute after such a kill still exits 75.
- An installed `<repo>/refresh-env` copy keeps the old code until the setup skill is re-run there.
- Quality regression (file_loc,design_score): the script grew by the second lock branch and its comments; the design score (92, threshold 70) is compared with the previous task's doc, not an earlier one of this task.
- Follow-up: T20261214-339983 (two waiters can both break a dead holder's lock; predates this task).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes — Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6 and 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the cause was clear from the code and reproduced directly
- Receiving code review (`superpowers:receiving-code-review`): no — the review findings were checked against the code and fixed, none pushed back
