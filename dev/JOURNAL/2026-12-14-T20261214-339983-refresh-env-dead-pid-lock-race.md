---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-395478 (review of PR 459, a defect that predates it)
related: [T20261214-395478]
description: two refresh-env waiters can both break a dead holder's lock, and the later one removes the live lock of the first
claimed_by:
claimed_role:
---

# T20261214-339983: refresh-env can let two runs hold the lock

## TLDR

- **Type**: bug
- **Problem**: two `refresh-env` waiters that read the same dead pid can both remove the lock, and the later one removes the lock the first has just retaken.
- **Solution**: only the waiter that holds a claim file inside the dead lock may remove it, and only while the lock still names that dead pid.

## Problem

- In `re-lock`, every waiter that reads a dead pid runs `rm -rf "$lock"`.
- If one retakes the lock between the other's `kill -0` and its `rm -rf`, the late `rm -rf` removes a live lock and both runs refresh at once.
- Effect: two `op inject` calls (so possibly two unlock prompts), and the hash files of one run can end up beside the `.env` of the other.
- Reproduced 2026-12-14 on `f476dbe1`, bash 3.2.57 and 5.3.9: a `kill` stub runs a second, real `re-lock` between the first one's check and removal.

```text
B holds the lock
A holds the lock too
```

- Done: a test drives that interleaving and only one run holds the lock.

## Context

- The helper is copied into each adopting repo as `<repo>/refresh-env` and run by direnv, hooks and scripts, so several waiters on one lock are normal.
- It needs a dead holder first (SIGKILL, crash, reboot), then two waiters within the same few milliseconds.

## Root cause

- `1password-env-setup/scripts/refresh-env.sh:178`: the dead-pid test and the removal are two steps, and nothing stops the directory from being replaced between them.
- Introduced in `0bfb8fc0` (2026-11-07, the first version). Oversight: `:173-174` guards the creating side with noclobber, and the breaking side has no such guard.
- T20261214-395478 saw it and left it out of scope.

## Solution

A new `re-break-dead <lock> <me> <dead-pid>`, called by `re-lock`:

- Take a claim, `$lock/break.<dead-pid>.<n>`, holding our pid, under `set -C`: one waiter gets it.
  - A claim of a live process means another waiter is breaking the lock: wait as usual.
  - A claim of a dead process, or an empty one over a minute old, was left by a killed breaker: try the next `<n>`.
  - Only a claim file that exists and is abandoned advances `<n>`; any other failed create (no directory, no permission, a claim gone before it is read) goes to the bounded wait.
  - No claim is removed on this path, so a slot seen as abandoned is never handed out twice.
- With the claim, read the pid again and remove the directory only if it is still `<dead-pid>`.
  - A retaken lock names another pid, so the late waiter leaves it alone.
  - While the claim is held, no one else can replace a dead holder's directory.
- A failed `rm -rf` now falls through to the bounded wait instead of looping at once.

The no-pid branch also deletes claim files over a minute old, next to the empty pid file:

- A claim can land in a directory that is just being created; if its creator is then killed, `rmdir` would fail on it forever.

Alternatives considered:

- Rename the directory aside, then delete it: rejected. The rename can take a live lock too, and putting it back races with a new `mkdir`.
- A second `mkdir` lock around the break: rejected. A killed breaker leaves it behind, and removing it has the same check-then-remove race.
- `flock` or `lockf`: rejected. Neither is on both macOS and Linux, and the helper is self-contained.
- Read the pid twice with no claim: rejected. It narrows the window and does not close it.

Limits:

- An installed older `<repo>/refresh-env` copy ignores claims until the setup skill is re-run there; its `rmdir` also fails on a no-pid lock that holds a claim, which then needs a new copy to clear.
- A claim created while the winner's `rm -rf` is running can leave the directory with no pid: runs exit 75 until the no-pid branch clears it, a minute later.
  - Retrying `rm -rf` is not the fix: the lock may be retaken by then.
- A killed breaker's pid reused by a long-lived process keeps the claim looking live, as a reused holder pid already does.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `1password-env-setup/scripts/refresh-env.sh` | 165-189 | `re-lock`, the new `re-break-dead` |
| `tests/1password_env_setup.bats` | 544-552, 969-996 | the lock tests; new ones go beside them |
| `1password-env-setup/SKILL.md` | the Safety bullet | state who may break a dead holder's lock |

## Test plan

- [x] A second real `re-lock` breaks and retakes the lock between the first one's check and removal: the first does not get it, the pid is the second's (bash and `/bin/bash`).
- [x] A live process's claim on a dead lock is respected: exit 75, lock still there.
- [x] A dead process's claim is passed over and the lock is broken.
- [x] A young empty claim is respected; an old empty one is passed over.
- [x] A dead lock that no claim can be created in exits 75 within the lock wait.
- [x] An old lock with no pid and an old claim is broken.
- [x] `bats tests/1password_env_setup.bats` passes.

## Done criteria

- [x] Only one run holds the lock in that interleaving: test "refresh-env lock: a late waiter leaves a retaken lock alone".
- [x] A killed breaker does not leave the lock stuck: test "refresh-env breaks a dead lock past a dead breaker's claim".
- [x] A dead holder's lock is still broken: test "refresh-env breaks a stale lock left by a dead process".

## Closed (2026-12-14)

- Shipped in PR #463; claim PR #461, design PR #462.
- Met: only the waiter that claims a dead lock removes it, and only while the lock still names that dead pid.
  - The interleaving is driven by test "refresh-env lock: a late waiter leaves a retaken lock alone", which failed on the old script.
  - All 85 tests in `tests/1password_env_setup.bats` passed on macOS; CI was green on the four bats shards (Linux).
- Also fixed by the same change: a run that could not remove a dead holder's lock looped without end; it now exits 75 after the lock wait.
- The limits under Solution stand; an installed `<repo>/refresh-env` copy keeps the old code until the setup skill is re-run there.
- Quality regression (file_loc): the script grew by the new `re-break-dead` function and its comments.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes — Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6 and 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the race was clear from the code and reproduced directly
- Receiving code review (`superpowers:receiving-code-review`): no — the review findings were checked against the code and fixed, none pushed back
