---
status: In Progress
estimation: 2
depends_on: [T20261211-414345]
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Pending-export marker: decisions-log change sets it, session hooks surface it (slice 2 of T20261112-143063)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-419206: Pending-export marker: decisions-log change sets it, session hooks surface it (slice 2 of T20261112-143063)

## Problem

- Slice 2 of umbrella T20261112-143063: when the decisions log changes (add, supersede, retire), record "rulebook export pending".
  - Surface it on the next session start and reply through the existing hooks so the dispatcher dispatches the export (one export per burst).
  - The marker clears when an export completes; no-op when the config key (T20261211-414345) is unset.
- Scope
  - Marker is a file beside the decisions log; written by `ledger.sh decision` writes, read by a hook script.
  - Bats tests with temp files only.
- Done looks like
  - Changing the log yields a marker shown at next start or reply and cleared after export; unset key means no marker and no output.
