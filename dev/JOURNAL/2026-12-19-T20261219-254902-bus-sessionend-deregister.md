---
status: Done
estimation: 1
source: owner conversation 2026-12-19 (job 59)
type: feature
description: SessionEnd hook drops this session's bus registration at once on a clean exit
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261219-254902: Bus SessionEnd deregister

## Problem

- **Type**: feature
- Owner asked: "today, when a cc session exit, do we de-register the bus?" Today it does not.
  - Bus hooks in `hooks/hooks.json`: SessionStart `_bus/bus.sh deliver --register` and `watch`, UserPromptSubmit `deliver`, Stop `watch`; no SessionEnd hook.
  - Dead entries are only hidden by the pid + pid_start liveness check in `peers`/`info`, and dropped lazily (next registration of a same-profile session with nothing unread, daily `prune`, `prune --registry`). See `_bus/README.md` and `bus/SKILL.md`.
- Owner decision: asked "Say 'go' if you want that hook added as a task and driven to merge", the owner answered "644 go".

## Design decisions

- Owner chose "644 go": add a SessionEnd hook that drops this session's registration at once on a clean exit, keeping any unread mailbox; lazy cleanup stays for crashes and kills.
- Points to settle:
  - Identity: the same one registration used (pid + pid_start / anchor); never another live session's entry.
  - Unread mailbox kept, so the label is "known but dead" (queued with the not-live warning) as today; the watcher of this session stops; primary passes to the next oldest live session as today.
  - SessionEnd `reason` `clear` / `resume` (same process, new session id) must not unregister.
  - Hook is fast, silent, best-effort, always exits 0, and is a no-op when the profile has no bus config.

## Test plan

- Bats: clean exit removes only this entry; unread mailbox survives and a later send queues with the not-live warning; another live session of the profile is untouched; clear/resume do not unregister; no-bus-config no-op; second call idempotent.
- Docs: `_bus/README.md` (command table, Dead sessions paragraph), `bus/SKILL.md` if it states when sessions leave, `hooks/hooks.json`.

## Solution

- `bus.sh leave` (SessionEnd hook, timeout 5) in `_bus/bus.sh`:
  - Entry found by session id, or by this process (pid + pid_start); never another session's entry.
  - Unread mailbox: entry kept, `pid_start` set to `left` (never matches a process), so the label is known but dead and a send queues with the not-live warning.
  - No unread: entry dropped. Own watcher killed. Reasons `clear` and `resume` do nothing.
  - Silent, always exit 0, no-op without bus config or registry.
- Alternative rejected: always drop the entry. A note queued to the label would then hit "unknown recipient" and the unread note would be stranded.

## Done criteria

- Clean exit removes only this entry: `tests/bus_leave.bats` tests 1, 7.
- Unread survives, send queues with warning, restart gets notes: test 3; read mailbox gives unknown label: test 4.
- Primary passes on: test 2. Watcher stops: test 8.
- clear/resume no-op: tests 5, 6. No config no-op: test 9. Idempotent: test 10. Hook wiring: test 11 and `tests/bus_hooks.bats`.

## Solution

- `bus.sh leave` (SessionEnd hook, timeout 5) in `_bus/bus.sh`:
  - Entry found by session id, or by this process (pid + pid_start); never another session's entry.
  - Unread mailbox: entry kept, `pid_start` set to `left` (never matches a process), so the label is known but dead and a send queues with the not-live warning.
  - No unread: entry dropped. Own watcher killed. Reasons `clear` and `resume` do nothing.
  - Silent, always exit 0, no-op without bus config or registry.
- Alternative rejected: always drop the entry. A note queued to the label would then hit "unknown recipient" and the unread note would be stranded.

## Done criteria

- Clean exit removes only this entry: `tests/bus_leave.bats` tests 1, 7.
- Unread survives, send queues with warning, restart gets notes: test 3; read mailbox gives unknown label: test 4.
- Primary passes on: test 2. Watcher stops: test 8.
- clear/resume no-op: tests 5, 6. No config no-op: test 9. Idempotent: test 10. Hook wiring: test 11 and `tests/bus_hooks.bats`.

## Closed (2026-12-19)

- Shipped in PR #730; owner approval "644 go".
- Met: all criteria above; bus suites green locally; docs updated (`_bus/README.md`, `bus/SKILL.md`, `hooks/hooks.json`).
- Not covered: a crash or kill runs no hook; lazy cleanup stays.
- Quality probe: skipped, no scanner run for this shell change.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the code
- Verification (`ccxp-skills:verification-before-completion`): yes, bus suites, shellcheck, doc lint
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review (`superpowers:receiving-code-review`): no, both independent reviews were clean bills (the CI skill-size ratchet was fixed by trimming `bus/SKILL.md`)
