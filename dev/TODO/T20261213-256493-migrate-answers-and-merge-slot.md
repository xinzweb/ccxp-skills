---
status: In Progress
estimation: 1
source: owner request, conversation 2026-12-13 ("4 fix it")
description: /migrate answers get overwritten in the session-isolation unit; add session.sh merge-slot to fold one slot folder into another
claimed_by: cc1-9f320372:660bdf3ae1677169
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261213-256493: Keep /migrate answers verbatim and add a session slot merge

## Problem

- **Type**: bug
- Observed on 7.9.1: `migrate.sh answer 7.8.0-session-isolation thread:<slug> pointer` returned 0, yet the review file later held a conflict candidate (lawyer, trade, cui.family) instead.
- Thread answers were also lost after a later `dry-run`; the review file is regenerated from a volatile classification and keeps answers only for rows still unplaced.
- Parallel `answer` calls race (read-modify-write of the review file without a lock).
- A hub anchor answer (pointer lists lawyer, trade, cui.family as members) must never be replaced by a member slot.
- Missing tool: no safe way to merge one session slot folder into another (backup, lock, renumber refs with aliases).
