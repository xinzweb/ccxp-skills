---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-837433 (review of PR 449, defects that predate it)
related: [T20261214-837433, T20261107-939110]
description: refresh-env can hang past its op timeout, and a sourced run loses the caller's traps
claimed_by:
claimed_role:
---

# T20261214-246580: refresh-env timeout can hang, and a sourced run takes the caller's traps

## TLDR

- **Type**: bug
- **Problem**: `refresh-env` can outlive its `op` timeout, signal a freed PID, and take over a sourced caller's traps and shell.
- **Solution**: SIGKILL on timeout, forget `op`'s PID once reaped, and run a sourced refresh in a subshell that watches its caller.

## Problem

All three reproduced on `976ee856` with a fake `op` (bash 3.2 and 5.3 on macOS):

```text
1. op ignores TERM, REFRESH_ENV_OP_TIMEOUT=1      -> rc=75 after 8s (the stub's whole sleep)
2. TERM sent right after the final mv             -> kill log: -KILL <pid of the reaped op>
3a. caller traps INT/TERM/HUP, one good refresh   -> `trap -p` afterwards prints nothing
3b. same caller, TERM mid-refresh                 -> the caller's shell exits 75; its trap never runs
```

## Context

- Sourcing caller today: `1password-env-setup/scripts/1password-env-setup.sh:14` (calls `refresh-env` at line 78).
- The installed `<repo>/refresh-env` is executed, not sourced (`1password-env-setup.sh:23`).

## Root cause

- Timeout: `1password-env-setup/scripts/refresh-env.sh:100-101` sends TERM, then `wait`s without a bound. From the first version (`0bfb8fc0`, 2026-11-07); oversight: `c871e3ec` moved only the signal trap to SIGKILL.
- Freed PID: `refresh-env.sh:97` sets `_RE_PID`, nothing clears it. From `b212a4d2`. `re-stop-op` also falls back to `$!` (`:79-80`), which still names the reaped `op`, so clearing `_RE_PID` alone is not enough.
- Caller traps: `refresh-env.sh:224` installs traps with `exit 75` in whatever shell calls the function, and `:228`/`:234` reset them to default. From `b212a4d2`; oversight: `:243` already protects a sourced caller's EXIT trap.

## Solution

- Timeout path calls `re-stop-op` (SIGKILL, then wait).
- After `op` is reaped (normal end, timeout, signal): set `_RE_BANG` to its PID, clear `_RE_PID`.
- Move the locked part of `refresh-env` into `re-refresh-locked`:
  - direct run: called in-process, unchanged contract (a signal exits 75);
  - sourced: called in a `( )` subshell, so its traps and `exit` never touch the caller.
- A signal that kills only the caller does not reach the subshell, so `re-run-op` checks the caller's PID before starting `op` and on every tick; a gone caller means stop `op`, clean up, exit.
  - The caller is the shell that called `refresh-env`, not `$$` (the top shell): in `( refresh-env ) &` or `refresh-env &` they differ. bash 3.2 has no `BASHPID`, so take it with `exec sh -c 'echo "$PPID"'`.
  - The lock records the same way the PID of the shell doing the refresh, not `$$`.
- Sourced, on INT: after cleanup the subshell drops its trap and kills itself with INT. bash takes a child that exits normally to have handled the Ctrl-C, and lets the caller go on.

Behaviour change for a sourced caller: the helper no longer exits the caller's shell, so the signal has the effect it has on any foreground child.

- Ctrl-C (group INT): an untrapped caller dies by INT; a trapped one runs its trap and sees 130.
- TERM or HUP to the group: the caller's own action; if its trap returns, the call returns 75.
- A trapped signal sent to the caller alone runs after the refresh ends (at most the `op` timeout); an untrapped INT sent to it alone is discarded by bash.
- A signal the caller ignores still stops the refresh (75), as today: an ignored INT is read with `trap -p INT` before the subshell traps it, and is not re-raised.

Alternatives considered:

- Save with `trap -p`, restore, re-raise the signal in the caller's shell: rejected. A caller trap that returns would resume a half-cleaned refresh, with our cleanup already done under it.
- Subshell without the caller check: rejected, a TERM to the caller alone would leave `op` waiting up to the timeout.
- TERM, grace period, then KILL on timeout: rejected, more code for an `op` whose partial output is deleted anyway.

Left as is:

- A dead caller its parent has not reaped still passes `kill -0`, so the refresh completes, bounded by the `op` timeout.
- bash may reap `op` during the last 0.1s `sleep`, before the script notices; a signal there still targets the freed PID (needs PID reuse inside one tick).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `1password-env-setup/scripts/refresh-env.sh` | 76-108, 192-237 | the three fixes |
| `tests/1password_env_setup.bats` | 338-352, 616-732 | new tests; the signal tests, sourced today, move to the direct run |
| `1password-env-setup/SKILL.md` | the `refresh-env` helper section | state the sourced and timeout behaviour |

## Test plan

- [x] An `op` that ignores TERM is ended at the timeout.
- [x] A TERM after `op` was reaped sends no SIGKILL.
- [x] A sourced refresh leaves the caller's traps unchanged.
- [x] A group INT, TERM or HUP mid-refresh runs a trapped caller's trap and keeps its shell (INT: 130; TERM, HUP: 75), under bash and `/bin/bash`.
- [x] A group INT ends an untrapped sourced caller by INT.
- [x] A caller that ignores INT gets 75 and keeps running.
- [x] A TERM to a sourced caller alone ends it by TERM; `op`, lock and temp files go.
- [x] A TERM to a `( refresh-env ) &` subshell, the top shell living, stops `op`.
- [x] A `refresh-env &` whose parent exits still completes.
- [x] A sourced refresh whose caller died never starts `op`.
- [x] The existing signal tests, moved to the direct run, still pass (`bats tests/1password_env_setup.bats`).
  - `_term_before` keeps its DEBUG trap by setting `_RE_DIRECT=1` after `source`.

## Done criteria

- [x] Timeout holds against a lost TERM: test "refresh-env ends an op that ignores TERM at the timeout".
- [x] No signal to a reaped `op`: test "refresh-env TERM after op was reaped signals nothing".
- [x] A sourced run keeps the caller's traps and shell: tests "sourced refresh-env ..." in `tests/1password_env_setup.bats`.

## Closed (2026-12-14)

- Shipped in PR #455 (`36c4aaf2`, `585c77cd`); claim PR #453, design PR #454.
- Met: all three defects reproduced by a test and fixed. 68 tests in `tests/1password_env_setup.bats` pass; CI green on the four bats shards (Linux).
- Added by the review of PR 455:
  - the lock's PID is taken before `mkdir`, not between `mkdir` and the pid write;
  - the traps read the directory from a variable, so its name is no longer evaluated as code on a signal.
- Two limits of the design text above, settled at implementation:
  - INT already ignored when the shell started cannot be trapped by bash at all, so it does not stop the refresh (as before);
  - a direct run is told from a sourced one by `_RE_DIRECT`, set only when the file is executed.
- An installed `<repo>/refresh-env` copy keeps the old code until the setup skill is re-run there.
- Quality regression (file_loc): the script grew by the sourced-run handling (caller watch, INT re-raise) and their comments; the longest function got shorter (46 to 39 lines).
- Follow-up: T20261214-395478 (a kill during the lock `mkdir` leaves a lock that is never broken; predates this task).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — code-class, the skill was not loaded; the tests were written first and seen failing on the old script
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6 and 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the causes were clear from the code and reproduced directly
- Receiving code review (`superpowers:receiving-code-review`): no — the review findings were reproduced and fixed, none pushed back
