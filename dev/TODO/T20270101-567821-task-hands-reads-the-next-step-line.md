---
status: In Progress
estimation: 1
source: owner, 2027-01-01
related: [T20270101-237186]
description: /task hands reads a task's "Your next step" line as its question, and the rule for writing it is set down once
claimed_by: cc1-9f320372:e454714d210d768a
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20270101-567821: /task hands reads the "Your next step" line

## Problem

- **Type**: bug
- `/task hands` prints `asks: NOT WRITTEN` for a task whose file says what is asked in a `**Your next step:** ...` line under the title: `task/scripts/hands.py` reads only "decisions needed" style headings.
- A `Reply: ...` line, the shortest answers, is not read either.
- A heading such as `Open questions (1 answered, 2 open)` is read as settled.
- No doc says that whoever marks a task as waiting for the owner writes the question down.

## Done criteria

- [ ] The line is the first source of a task's question, shown as `asks [next step]:`; headings are the fallback.
- [ ] A `Reply:` line is shown as it is, and `task/verbs/hands.md` takes the short answer from it.
- [ ] The rule is written once (`lifecycle.md`) and linked where the mark is set.
- [ ] A heading with items still open is read.
