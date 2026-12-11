---
status: In Progress
estimation: 1
type: bug
tier: 1
source: CI run 48784733926 (main push 2026-12-11), RCA this conversation
description: bus.bats "4 writers x many notes" fails under bats --jobs; test hides the failing send reason
claimed_by: cc1-9f320372:bc85870f6ff3ea9a
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-381445: bus.bats 4-writer stress test flakes under bats --jobs

## Problem

- **Type**: bug
- Owner rule: "if you detect the CI failure, ... immediately started investigation and create new task, top it, and drive it right away."
- Run https://github.com/xinzweb/ccxp-skills/actions/runs/48784733926 (tests, shard 3/4): `not ok 181` at `tests/bus.bats:327` (`[[ "$output" != *FAIL* ]]`), so at least one `bus_cmd_send` failed.
- Trigger window: PR #97 (T20261016-393753) runs 4 bats jobs per shard on a 4-core runner, starving the reader drain.
  - Suspects (Unconfirmed): "mailbox full" (`BUS_FULL_NOTES` default 500 unread vs 4x250 notes) or send lock timeout.
  - The test turns every failure into a bare `echo FAIL`, so the log cannot prove which.
- Not reproduced locally with 3 concurrent copies on 18 cpus.
- Done looks like:
  - the integrity test no longer depends on the mailbox-full cap (own test covers the cap);
  - a failing send reports its real message and the test prints it;
  - several green CI reruns on the fix PR.
