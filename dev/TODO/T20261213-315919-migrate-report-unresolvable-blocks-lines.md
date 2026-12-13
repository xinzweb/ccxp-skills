---
status: In Progress
estimation: 1
source: work-session report via the bus, 2026-12-13 (gap found after running the migration on its repos)
related: T20261124-177980
description: todo-deps.sh migrate leaves blocks lines that name ids with no task file, or free text, so lint keeps warning; decide and implement a safe, visible behaviour
claimed_by: cc1-9f320372:82f1c54bff58dcd8
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261213-315919: migrate and unresolvable blocks lines

## Problem

- **Type**: bug
- `migrate` leaves a `blocks:` line as-is when it names an id with no task file, or holds free text; lint then warns on it forever.
- Done: the behaviour is decided and recorded here, then implemented. Candidates: report and keep with a clear warning naming the file, line and missing id, or an opt-in `--prune-missing`.
- Hard rule: free text is never dropped silently.
- Bats test for each case.
