---
status: Done
estimation: 1
source: T20261218-385153 close, 2026-12-19 (owner "n30 ok")
description: `task_claim.sh reclaimable` should treat a claim whose clone is gone (host-state gone) as reclaimable in any status, including Design
type: bug
related: T20261218-385153
claimed_by:
claimed_role:
claimed_session:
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

## TLDR

- `_tc_reclaim_decide` answers `reclaimable` for a gone clone in any status; a live, unknown or dead holder outside In Progress and Review stays `live`.
- The takeover's close and docs modes stay with active tasks (`claim-takeover.sh`).
- Written by the local model, reviewed and completed by Claude.

## Solution

- The status gate in `_session/task_claim.sh` lets `host_state=gone` through to the pre-checks (empty claim, human claimant, live CI).
- `claim-takeover.sh` needs an active status for `close` and `docs`: an existing test showed the wider gate would close other tasks.
- **Rejected**: moving the `gone` check above the pre-checks (it would reclaim a human's claim or a task with a live CI run).

## Test plan

- `tests/task_claim_gone.bats`, `tests/task_claim.bats`, the takeover tests.

## Done criteria

- [x] A gone clone is reclaimable in Open, Design, In Progress, Review and Blocked: `tests/task_claim_gone.bats`, "gone: reclaimable in any status".
- [x] Alive, unknown and dead holders in Design stay live: `tests/task_claim_gone.bats`, "a holder alive or unknown".

## Closed (2026-12-26)

- Shipped in the PR that carries this note.
- Quality regression (design_score, shellcheck_info, shellcheck_warning, shellcheck_error, max_fn_lines, file_loc): the probe compares the files of this task with those of the last one; this is a few lines in two large shell files and their tests. The design is short, for a small bug (76, pass mark 70).

## Skills invoked

- TDD (`ccxp-skills:tdd`): the failing test was written before the local model ran
- Verification (`/check done`): `/pr address` gates
- Diagnosing bugs (`/diagnose`): no
- Receiving code review: see the PR comments
