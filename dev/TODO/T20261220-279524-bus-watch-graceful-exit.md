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

## Problem

- **Type**: bug
- Claude Code showed the owner "Stop hook failed / The hook exited with code 144. See /hooks."; owner: "I don't like it, can you fix it? even it's our stop hook, I'd like a gracefully exit."
- 144 = 128 + 16: the watcher (`_bus/bus.sh watch`, async + asyncRewake, timeout 28800) was killed by a signal (SIGURG on macOS) while polling; it only has an EXIT trap.
- `_session/session.sh touch` (Stop, timeout 5) can also end on its timeout path with a non-zero code.
- Done looks like:
  - every ending that is not a note delivery exits 0 and removes the pid file (HUP INT TERM URG PIPE, stdin EOF if a path)
  - exit 2 stays for a real delivery only
  - `session.sh touch` exits 0 on its timeout path
  - bats test per signal, plus delivery, second watcher, orphan detection
  - finding recorded: can a delivery avoid the "Stop hook blocking error" label and keep the wake-up
