---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-837433 (review of PR 449, defects that predate it)
related: [T20261214-837433, T20261107-939110]
description: refresh-env can hang past its op timeout, and a sourced run loses the caller's traps
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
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
- A signal that kills only the caller does not reach the subshell, so `re-run-op` checks `kill -0 "$$"` before starting `op` and on every tick; a dead caller means stop `op`, clean up, exit.

Behaviour change for a sourced caller: a signal now has the caller's own effect (its trap, or death by that signal) instead of an exit 75 forced by the helper.

- A trapped signal sent to the caller alone runs after the refresh ends (at most the `op` timeout), as for any foreground child.

Alternatives considered:

- Save with `trap -p`, restore, re-raise the signal: rejected. A caller trap that returns would resume a half-cleaned refresh, and bash 3.2 has no `BASHPID` to re-raise to.
- Subshell without the caller check: rejected, a TERM to the caller alone would leave `op` waiting up to the timeout.
- TERM, grace period, then KILL on timeout: rejected, more code for an `op` whose partial output is deleted anyway.

Left as is: bash may reap `op` during the last 0.1s `sleep`, before the script notices; a signal there still targets the freed PID (needs PID reuse inside one tick).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `1password-env-setup/scripts/refresh-env.sh` | 76-108, 192-237 | the three fixes |
| `tests/1password_env_setup.bats` | 338-352, 616-732 | new tests; signal tests move to the direct run |
| `1password-env-setup/SKILL.md` | the `refresh-env` helper section | state the sourced and timeout behaviour |

## Test plan

- [ ] An `op` that ignores TERM is ended at the timeout.
- [ ] A TERM after `op` was reaped sends no SIGKILL.
- [ ] A sourced refresh leaves the caller's traps unchanged.
- [ ] A group TERM mid-refresh runs the caller's trap, returns 75, and keeps the caller's shell.
- [ ] A TERM to a sourced caller alone ends it by TERM; `op`, lock and temp files go.
- [ ] A sourced refresh whose caller died never starts `op`.
- [ ] Existing direct-run signal tests still pass (`bats tests/1password_env_setup.bats`).

## Done criteria

- [ ] Timeout holds against a lost TERM: test "refresh-env ends an op that ignores TERM at the timeout".
- [ ] No signal to a reaped `op`: test "refresh-env TERM after op was reaped signals nothing".
- [ ] A sourced run keeps the caller's traps and shell: tests "sourced refresh-env ..." in `tests/1password_env_setup.bats`.

## Closed

Written at close.

## Skills invoked

Written at close.
