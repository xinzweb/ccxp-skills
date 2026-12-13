---
status: In Progress
estimation: 1
source: work-session report via the bus, 2026-12-13 (gap found after running the migration on its repos)
related: T20261124-177980
description: todo-deps.sh migrate leaves the legacy plain blocked-by frontmatter key behind, so the dependency is listed twice; convert it into depends_on and remove the key
claimed_by: cc1-9f320372:49d09246f7f3d957
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261213-342026: migrate handles the legacy blocked-by frontmatter key

## Problem

- **Type**: bug
- Found after `todo-deps.sh migrate` (T20261124-177980) ran on two consumer repos: the plain `blocked-by:` key was left in 3 + 5 task files.
- Result: the dependency shows twice, once in `blocked-by:` and once in the new `depends_on`.
- Done: `migrate` converts `blocked-by:` into `depends_on`, deduplicating against existing entries, and removes the old key.
- Running `migrate` again changes nothing (idempotent); `--dry-run` reports the conversion.
- Bats test for both the conversion and the rerun.
