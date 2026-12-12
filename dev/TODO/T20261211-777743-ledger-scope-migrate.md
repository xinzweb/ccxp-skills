---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 7 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-186336]
description: Ledger scope-migrate: backfill repo on legacy rows
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-777743: Ledger scope-migrate: backfill repo on legacy rows

## Problem

- **Type**: feature (sub-task 7 of T20261211-307689; design in that file)
- Backfill `repo` on existing rows (umbrella section 4; decision Q3: shown once everywhere, then backfilled by repo).

## Scope

- `ledger.sh scope-migrate [--dry-run]`, idempotent; infers `repo` from the first `file://` line of the context file matched against the `/repo scan` registry, then from the `t<taskid>` in the context file name.
- Rows that stay empty are printed; `ledger.sh scope n12 repo` assigns one by hand.
- Backup to `.bak-<UTC>-<pid>` before the first write; rollback is restoring it.

## Test plan

- [ ] Migration bats with invented rows: inference order, dry run writes nothing, second run changes nothing, rollback from `.bak` restores the file.

## Done criteria

- [ ] Existing ledger migrated without loss: migration case plus `.bak` check in `tests/ledger.bats`.
