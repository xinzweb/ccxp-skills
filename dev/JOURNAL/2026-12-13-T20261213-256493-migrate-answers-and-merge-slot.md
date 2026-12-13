---
status: Done
estimation: 1
source: owner request, conversation 2026-12-13 ("4 fix it")
description: /migrate answers get overwritten in the session-isolation unit; add session.sh merge-slot to fold one slot folder into another
claimed_by:
claimed_role:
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

## Root cause

- The review file listed only unplaced rows and was the sole answer store: a row the classifier later placed (its evidence, a thread briefing or a hub changed between runs) lost its answer on the next regeneration, and apply ignored answers for placed rows.
- `answer` was an unlocked read-modify-write of the review file, so parallel answers (and an answer racing a dry-run) overwrote each other.

## Solution

- `session.sh migrate-isolation --answer` records an answer under a lock in the review file and `migration-answers.tsv`; answers win over the classifier at apply, survive dry-run and questions, and are kept when a row leaves the ledger.
- `session.sh merge-slot <from> <into> [--dry-run]` folds one slot into another (see `_session/README.md`).
- Tests: `tests/session_migrate_isolation.bats` (answers), `tests/session_merge_slot.bats`.
