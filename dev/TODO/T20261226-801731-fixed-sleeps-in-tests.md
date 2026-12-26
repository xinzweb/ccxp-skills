---
status: Open
scheduled: 2026-12-21
estimation: 1
type: chore
source: T20261226-408699, rules for deterministic tests, 2026-12-26
description: Replace the fixed sleeps in the tests with waits for a condition
---

# T20261226-801731: Replace the fixed sleeps in the tests with waits for a condition

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: chore. Rule 2 of `dev/docs/deterministic-tests.md`: wait for a condition with a limit, never for a fixed time.
- 41 fixed `sleep`s under 10 s, outside wait loops and background processes, in 23 bats files (counted 2026-12-26).
- Worst: `tests/hud_web.bats` (8), `tests/rulebook_pending.bats` (3), `tests/bus.bats` (3); then two each in files such as `tests/idle_watch.bats`, `tests/lock.bats` and `tests/hud_data.bats`.
- Some are sound (a sleep that is the program's own work, or that passes a one-second clock tick): look at each, do not replace them blindly.
