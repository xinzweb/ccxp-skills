---
status: Done
scheduled: 2026-12-28
estimation: 1
source: owner request, conversation, 2027-01-01
description: the terminal bell is quiet at night, rings at most once a minute, and rings twice when a quick answer asks a question
type: feature
related: T20261227-384897
claimed_by:
claimed_role:
claimed_session:
---

# T20270101-358852: Bell quiet at night and once a minute

## TLDR

- **Type**: feature
- **Problem**: the bell rings at any hour, rings again for every job that finishes, and stays silent when a quick answer ends with a question.
- **Solution**: no bell from 23:00 to 07:00 local time, at most one signal a minute with "needed" over "finished", and a question rings twice however quick the turn was.

## Problem

- The bell exists (T20261227-384897, released since 10.13.0): one for a long turn or a finished job, two to decide.
- Asked for again on 2027-01-01 with three things it does not do (*verified* in `hooks/bell.jq` on `main` at `a7033e16`):
  - no time of day is read anywhere in the rule;
  - `rung` only holds back a dialog for 5 s, so five jobs that finish within a minute ring five times;
  - `$watching` silences a question at the end of a turn under 60 s that the owner typed.

## Context

- He works through tmux and mosh; the bell is a bare BEL returned as `terminalSequence`.
- `CCXP_BELL=0` is the one off switch and stays so; no new setting.

## Solution

All in `hooks/bell.jq`; `hooks/bell.sh` does not change.

- **Night**: from 23:00 to 07:00 by the local clock (`localtime`) nothing rings, dialogs included.
  - A question or waiting item that did not ring, at night or because of the minute rule, is not recorded as rung, so it can ring later.
- **One a minute** (`.heard`, the last bell of any kind, and `.rung`, the last two, in the session's state file):
  - one bell is dropped when any bell rang in the last 60 s;
  - two bells from a turn's end are dropped when two rang in the last 60 s, and still ring after one;
  - a dialog keeps its own rule (nothing within 5 s of two bells): Claude Code is blocked until he answers it.
- **Quick question**: a new question to him rings twice also when he typed the turn under 60 s ago. A new `Next:` item alone stays silent there.

Rejected:

- A second variable for the quiet hours: one switch is enough, and the hours were given.
- One minute shared by all sessions: a bell marks the tmux window it comes from, and holding it back for another session's bell would lose that mark.
- Holding a second dialog back for a minute: a missed dialog blocks the session.

## Test plan

- [x] `bats tests/bell_hook.bats`, new cases written first and seen red
- [x] `claude plugin test .`
- [x] Real interactive session in a tmux server of its own, a stub model on 127.0.0.1, bare BEL bytes counted: once, twice, none at night

## Done criteria

- [x] Nothing rings from 23:00 to 07:00: `tests/bell_hook.bats`, the night cases.
- [x] At most one signal a minute, two bells still after one: `tests/bell_hook.bats`, the minute cases.
- [x] A quick answer that asks rings twice, one that asks nothing rings not at all: `tests/bell_hook.bats`.
- [x] `hooks/bell.md` says all three.

## Root cause

- Not a defect: `c1d45b31` (2026-12-27) built the bell without quiet hours or a rate limit, and chose silence for a quick turn on purpose (`$watching`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hooks/bell.jq` | `stopped`, `notified` | the rule |
| `hooks/bell.md` | "What rings when" | what the owner reads |
| `tests/bell_hook.bats` | all | the tests |
| `README.md` | "hooks/bell.sh" line | one-line summary |

## Closed (2027-01-01)

### Release notes

- The terminal bell is now silent from 23:00 to 07:00, by the clock of the machine that runs Claude Code.
- It rings at most once a minute in a session. If it must ask you something right after a "finished" bell, you still hear the two bells, and a permission prompt or dialog always rings.
- A quick answer that ends with a question now rings twice.
- `CCXP_BELL=0` still turns the whole bell off.

### What was checked

- `bats tests/bell_hook.bats`: new or changed cases red before each change (6, then 3 from the review), 53 of 53 green after.
- `claude plugin test .`: 436 pass, 0 fail. `claude plugin validate .`: passed.
- Real interactive sessions (Claude Code 2.1.358, tmux 3.6a on a socket of its own, a throwaway home and config folder, a stub model on 127.0.0.1, quick set to 8 s), bare BEL bytes counted in the pane's output:

| Case | Day | Night |
|---|---|---|
| quick answer, asks nothing | 0 | - |
| turn of 12 s | 1 | 0 |
| background job done within a minute of that bell | 0 | - |
| background job done more than a minute later | 1 | - |
| quick answer that ends with a question | 2 | 0 |
| question dialog (AskUserQuestion) | 2 | 0 |
| permission prompt | 2 | 0 |

- The tmux bell mark of the window was set exactly where a bell rang.

## Skills invoked

- task (new, claim), drive, check probe, pr address
