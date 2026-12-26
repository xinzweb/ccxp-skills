---
status: In Progress
estimation: 1
source: T20261218-385153 close, 2026-12-19 (owner "n30 ok")
description: `task_claim.sh reclaimable` should treat a claim whose clone is gone (host-state gone) as reclaimable in any status, including Design
type: bug
related: T20261218-385153
claimed_by: cc1-9f320372:797cc784430db744
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261219-379897: `task_claim.sh reclaimable` should treat a gone clone as reclaimable in any status

## Problem

- **Type**: bug.
- **Case**: T20261218-385153 sat at `status: Design` with `claimed_by: cc1-9f320372:0e6bbba08c1a7de6`, a deleted autopilot clone (host-state gone). `reclaimable` read it as `live`, so only the owner force path (`/address-pr --force-claim`, `acquire --force`, claim PR #739) could close the task.
- **Cause**: the status gate at `_session/task_claim.sh:357-360` returns `live` for any status other than In Progress or Review, before the `host_state` check (`gone` at `:397`) is reached.
- **Want**: a holder whose clone is gone (`host_state=gone`) is `reclaimable` in any status (Open, Design, ..), with no wait; a status other than In Progress/Review with a live or unknown holder stays `live`.
- **Test**: `tests/task_claim.bats`, a Design-status claim with host-state gone reads `reclaimable`; the same claim with host-state alive or unknown reads `live`.
- Not in scope: human-assigned claims (never auto-reclaimable, `:391`).
