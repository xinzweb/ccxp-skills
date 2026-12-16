---
status: Done
estimation: 2
target-repo: Synx-Data-Labs/synxdb-build-pipeline
source: follow-up of T20261125-264487 (retire blocks); cross-repo, drive after the plugin release carrying it
scheduled: 2026-12-14
related: T20261125-288322
description: Migrate synxdb-build-pipeline task files from blocks to depends_on with todo-deps.sh migrate, after the installed plugin carries the derived-dependants readers
---

# T20261125-315142: Migrate synxdb-build-pipeline from `blocks:` to `depends_on`

## Problem

- **Type**: chore
- That repo has hundreds of task files and its autopilot cycles use the installed plugin: migrate only after the release with the compat-reading plugin is installed there.
- Do (in a fresh clone of the target repo): `todo-deps.sh migrate --dry-run` and review the report (unknown ids, files that cannot convert); run `migrate`; its lint passes; one PR through its own gates.
- Read-only dry run first, written to this task's Closed section.

## Closed (2026-12-16)

- Closed as moved, not implemented here: the work lives in the work session's queue (Synx build-pipeline repo), now task T20261215-100915, which merges this task with T20261124-177980.
- That repo had already migrated to `depends_on`, so the new task covers the read-only report plus one leftover `blocks:` line.
- Owner words (2026-12-15): "let's bus them out to work session and let it secure the new tasks there, and then here, we can remove them from the queue."
- Source of the confirmation: work session reply by bus 2026-12-15.
- The script this task relied on, `todo-deps.sh migrate`, already ships here (T20261125-366351).
