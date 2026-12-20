---
status: In Progress
estimation: 1
source: owner, this conversation, 2026-12-20
description: Stop hook bus.sh watch must exit 0 on every non-delivery ending (no exit 144)
type: bug
claimed_by: cc1-9f320372:600f85e72495207f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-279524: Bus Stop hook exits gracefully (no "exit code 144")

## TLDR

- **Type**: bug
- **Problem**: Claude Code shows "Stop hook failed / The hook exited with code 144" (144 = 128 + signal 16) for the async Stop watcher (`_bus/bus.sh watch`), which only had an EXIT trap.
- **Solution**: trap HUP INT QUIT TERM URG PIPE USR1 USR2 in the watcher and in `session.sh touch`, exit 0 and remove the pid file; keep exit 2 for a delivery only; label the wake-up as a bus note through `rewakeSummary` / `rewakeMessage`.

## Problem

- Owner: "I don't like it, can you fix it? even it's our stop hook, I'd like a gracefully exit."
- Before: `_bus/bus.sh:1095` had only an EXIT trap, so any signal ended the watcher with 128+N (old code, red run: every per-signal test in `tests/bus_watch_signals.bats` fails).
- Done: every ending that is not a note delivery exits 0 with the pid file removed; exit 2 stays for a real delivery; `session.sh touch` always exits 0.

## Context

- Claude Code 2.1.353 (verified with `claude -p --input-format stream-json` against a local mock API, fake hooks in a temp config dir):
  - Hooks run as `/bin/sh -c <command>`; stdin gets the hook JSON and then EOF at once, so stdin EOF is never an ending (test: "a closed stdin is not an ending").
  - A new turn does not replace a running async Stop hook: three turns gave three concurrent hook processes (our one-watcher-per-session pid file makes the extra ones leave at once).
  - The reported code is 128 + the signal Claude Code itself sent, whatever the hook then does (verified): a hook timeout sends TERM and logs "Hook Stop (Stop) error: status code 143" even though the fixed watcher exits 0 at once and removes its pid file; session teardown logs 137 (TERM then KILL within a second). The binary has `convertProcessSignalToExitCode`.
  - Exit 2 from an `asyncRewake` hook wakes the model (a new turn starts). Default text the model sees: `<summary>Stop hook feedback</summary>` and `Stop hook blocking error from command "Stop": <stderr>`.
- Signal 16 is SIGURG on macOS (`kill -l 16`), and SIGURG is ignored by default: a bash sent it survives (verified for /bin/sh, /bin/bash and bash 5). So 144 means Claude Code sent signal 16 to the hook and reported it; we could not make Claude Code send it (timeout gives 143, teardown 137), so the path that sends 16 is **inferred, not reproduced** (a Claude Code cancel path of a running async hook in an interactive session).
- Consequence: a kill that Claude Code starts is labelled by Claude Code and no hook behaviour changes the label. What a hook controls is that it never dies of a stray signal, ends by itself before the timeout (deadline 28740 s of 28800 s) and always exits 0 when it ends by itself.
- Where a trap cannot help: SIGKILL, a signal that arrives before bash installs the trap (a few ms after start), and the label of a kill Claude Code starts itself.

## Solution

- `_bus/bus.sh`: traps for HUP INT QUIT TERM URG PIPE USR1 USR2 installed first thing in `bus_cmd_watch`; the handler exits 0 (EXIT trap removes the pid file only when it owns it, kills the poll sleep). While a note is being taken (lock held) the handler waits for the commit and then returns 0, so no note is lost or double-delivered. The poll wait runs in the background and the shell `wait`s on it, so a signal is acted on at once instead of after the foreground `sleep`.
- `_session/session.sh`: `touch` runs through `session_touch_hook`: the work in the background (stdin kept), a deadline `SESSION_TOUCH_MAX` (default 4 s, under the hook's 5 s), the same traps; always exit 0.
- `hooks/hooks.json`: `rewakeSummary` "Bus note from another session" and `rewakeMessage` "A note arrived on the bus:" on both watch hooks. The model then sees `<summary>Bus note from another session</summary>` and `A note arrived on the bus: <note>` instead of "Stop hook blocking error from command". Verified on 2.1.346, 2.1.352 and 2.1.353 (wake-up still starts a turn); both fields are marked `@internal` in the schema, older versions ignore unknown keys as far as tested (2.1.346 is the oldest installed).
- Rejected:
  - Treat stdin EOF as an ending: it comes at start, the watcher would never wait.
  - Exit 0 with JSON on stdout to wake without exit 2: the docs list exit 2 as the only wake path for an async hook.
  - Drop the watcher from Stop: it re-arms the wake-up after every turn.

## Test plan

- [x] `tests/bus_watch_signals.bats`: one test per signal (HUP INT QUIT TERM URG PIPE USR1 USR2) with a fake parent: exit 0, pid file gone.
- [x] Same file: delivery exits 2; second watcher leaves at once and keeps the first one's pid file; orphan detection; deadline exit 0; prompt handling during a long poll; `session.sh touch` on its deadline and per signal; hooks.json fields.
- [x] Related suites stay green (`bus*.bats`, `session_*.bats`).
- [ ] Post-merge (owner): watch for the "Stop hook failed" line over a day of normal use. If it still shows, the kill is Claude Code's own (see Context) and the next step is a report to Claude Code; it cannot be reproduced without the owner's interactive session.

## Done criteria

- [x] No non-delivery ending exits non-zero (`tests/bus_watch_signals.bats`, tests "watch ends on SIG...").
- [x] Delivery still exits 2 (`tests/bus_watch_signals.bats`, "a delivery still exits 2...").
- [x] `session.sh touch` exits 0 on its timeout path (`tests/bus_watch_signals.bats`, "session.sh touch exits 0 at its own deadline...").
- [x] The wake-up is labelled as a bus note and still wakes (`hooks/hooks.json` Stop and SessionStart watch hooks; mock-API run recorded above).

## Root cause

- The watcher was written with only `trap bus_watch_cleanup EXIT` (`_bus/bus.sh`, added with the watcher in T20261123-352398); a signal kills bash before it can choose exit 0, and Claude Code reports the death as 128 + signal.
- Oversight, not a decision: the header says "Hooks never fail loudly: any problem is a silent exit 0".

## Repo file references

| File | Purpose |
|---|---|
| `_bus/bus.sh` | `bus_cmd_watch`, `bus_watch_cleanup`, `bus_watch_on_signal` |
| `_session/session.sh` | `session_touch_hook` |
| `hooks/hooks.json` | `rewakeSummary`, `rewakeMessage` |
| `tests/bus_watch_signals.bats`, `tests/fixtures/fake_parent.py` | the tests and the fake parent |
