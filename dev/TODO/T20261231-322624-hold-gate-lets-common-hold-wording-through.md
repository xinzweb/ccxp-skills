---
status: In Progress
estimation: 1
source: trials of the merge gate, 2026-12-31
type: bug
description: "The hold gate lets common hold wording through"
claimed_by: cc1-9f320372:1fc46c9455001643
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261231-322624: The hold gate lets common hold wording through

## Problem

- `address-pr/scripts/hold-gate.sh` reads a statement only at the start of a line, so a PR that plainly says it must wait is merged:
  - "Please do not merge until the vendor answers." and "WIP: do not merge".
  - A title ending in "(do not merge)" or "[DO NOT MERGE]".
  - A second sentence on a line, "Adds x. Do not merge until Friday.", and a table cell "| Do not merge |".
- Done when those are held (exit 31), prose that only mentions the words stays free, and the texts of the last 100 merged PRs are not held.
