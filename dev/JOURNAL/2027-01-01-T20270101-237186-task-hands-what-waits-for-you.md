---
status: Done
estimation: 3
scheduled: 2026-12-28
source: owner request, 2027-01-01
description: Read-only /task hands lists what waits for the owner and which to answer first
claimed_by:
claimed_role:
claimed_session:
---

# T20270101-237186: /task hands lists what waits for you and what to answer first

## TLDR

- **Type**: feature
- The HUD counts raised hands in two places (QUEUE and WORK) but nothing says what is asked or what to answer first.
- `/task hands`: one short screen with the one to answer first, up to five more, and the ones that look settled.

## Problem

- The HUD shows `🙋 n` in the queue cell and in the WORK row; reading them means opening task files and the ledger one by one.
- Open `next` items of the ledger wait for the owner too, and the HUD does not count them.
- The same matter often sits in two places (a task and a thread or Next item that names it).

## Solution

- `task/scripts/todo-hands.sh` collects facts and decides nothing; `task/verbs/hands.md` tells the model how to answer.
  - QUEUE uses the HUD's own `needs` rule (shared function in `hud/scripts/hud-lib.sh`), read at `origin/<default>` like the HUD.
  - WORK = threads in state `waiting-on-you`; NEXT = open Next items; hands are joined by task id.
  - Facts that speak for settled: task closed, parked or Done; all boxes ticked; a named PR merged or closed after the question was last asked; a newer active decision naming the task. A Next item of a closed thread only says so: threads also close when their job ends.
  - A question comes from the thread, the Next item, an `ext:` entry, or a "decisions needed" style heading in the briefing or task file; otherwise it is reported as not written.
- Open set, dependency counts and day arithmetic are shared with `todo-one.sh`.
- `/task one` also counts WORK threads and Next items as candidates; the persona routes "what is waiting for me" to `/task hands`.
- PR states are one GraphQL request, skipped with `--no-net`; nothing is written anywhere.

## Release note (what a user will notice)

- New: `/task hands` (`--all` for a table of every hand). It changes nothing.
- `/task one` may now answer with something that waits in a thread or a Next item.
- HUD numbers are unchanged.

## Test plan

- [x] `tests/task_hands.bats`: joins, QUEUE count equal to the HUD's, settled facts, no ledger, no queue, closed thread, odd characters, 60 hands, read-only.
- [x] `tests/task_one.bats`, `tests/hud_lib.bats`, `tests/hud_data.bats` stay green.
- [x] Eval entry added for `/task hands`; the command it asserts runs on the fixture (the eval itself, a paid model run, was not run).

## Done criteria

- [x] `/task hands` is in the verb table, README, HUD help and the persona.

## Closed (2027-01-01)

Shipped: `/task hands`, its script and tests, and the mentions in `/task one`, the persona, README and HUD help. A fresh review found ten defects; they were mended before the merge.

## Skills invoked

- `/task new`, `/pr address`
