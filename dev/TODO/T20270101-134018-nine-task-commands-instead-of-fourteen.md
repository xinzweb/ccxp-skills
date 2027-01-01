---
status: In Progress
estimation: 3
source: owner, 2027-01-01
description: The fourteen /task verbs become nine; every old name keeps working until the next major release
claimed_by: cc1-9f320372:914431fa38b478e1
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20270101-134018: Nine /task commands instead of fourteen

## Problem

- **Type**: chore
- `/task` has fourteen verbs and several overlap: `stage`, `top` and `bottom` all place a task in the queue; `track` is `new` from a link; `release` undoes `claim`; `hub` is `list` over many repos.
- `/task migrate` (move a task to another repo) is read as `/migrate` (data steps after a plugin update).
- The owner's words: "let's review the features of all the /task commands, and see if anything overlapping, and what we can do simplify it."

## Solution

- Nine verbs: `new`, `queue`, `claim`, `send`, `list`, `next`, `one`, `hands`, `sweep`.
  - `stage`, `top`, `bottom` become `queue` with a place word (`top`, `bottom`, `before T<id>`); no place word makes sure the task is queued.
  - `track` goes into `new` (a link instead of a description), `release` into `claim` (`claim release`), `hub` into `list --hub`.
  - `migrate` is named `send`.
- The old names stay as aliases with the same arguments and effect until the next major release.
- No script changes its name, flags or behaviour.

## Done criteria

- [ ] The router shows nine verbs and one old-to-new table.
- [ ] No rule of an old verb file is lost: this file says where each one went.
- [ ] Every place in the plugin that names an old form names the new one, unless the old name is meant.
- [ ] Release notes are written below; nothing is released or tagged.
