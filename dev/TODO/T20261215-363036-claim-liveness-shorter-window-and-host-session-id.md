---
status: Design
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d248), relayed by bus note, 2026-12-15
related: T20261019-187676
type: feature
description: Claim liveness - shorter stale window, taker's own PRs not activity, encoded hostname and session id suffix in claimed_by, leftover worktrees
claimed_by: cc1-9f320372:22c12903de2dc8f6
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261215-363036: Claim liveness: shorter stale window, hostname and session suffix in claimed_by

## Problem

- **Type**: feature
- Relayed through the work session (owner's request in the work profile, d248). Owner, verbatim: "shorter slaeness windows, and also put encoded hostname, and last N digits of session ID there, so that we can easily figure out whether that given session is alive or not."
- Case 1, a work-repo task (id suffix 263108):
  - It was claimed by `cc1-50ac6891:f40c...` (masked), a removed worktree on the same machine: `clone_path` missing, `last_seen` 2026-12-14T00:34Z.
  - `task_claim.sh reclaimable` still said `live`. `_tc_decide` needs both the last main commit touching the task file and the open-PR activity to be at least `TASK_CLAIM_STALE_DAYS` (default 2 days) old, and the taker's own fresh PRs (two of them) kept the window open.
  - `/address-pr` (entry gate, exit 21) and `claim-takeover.sh` then refused.
- Case 2, a work-repo task (id suffix 231381): the claim was held by a finished dispatcher job's worktree (the path still exists), and a new job from another worktree was refused.
- Ask (a), the window:
  - A shorter default `TASK_CLAIM_STALE_DAYS`, in hours, not 2 days.
  - The taker's own PRs (the PR author is the claimant) do not count as activity.
- Ask (b), liveness data in the id:
  - Extend `claimed_by` with an encoded hostname and the last N digits of the session id, so `reclaimable` can check liveness.
  - Same host: a process or session check. `clone_path` missing means dead at once.
  - Handle a finished job's leftover worktree (case 2): a claim whose job ended must not hold the task.
- Overlap, to settle at `/iterate`: `T20261019-187676` (In Progress, claimed) designs a host-local clone lock for orphaned claims and keeps the id format unchanged. This task adds the window change, the own-PR rule and the id extension; fold the shared parts into one design, do not build two lock mechanisms.
- Needs: bats tests (`tests/`) for each rule, and docs (`task/`, `claim/` skills, `lifecycle.md` where the window is described).
- Done looks like: a claim by a dead same-host session or a removed worktree is `reclaimable` within the new short window (immediately when `clone_path` is gone), and the taker's own PRs no longer reset the window.
