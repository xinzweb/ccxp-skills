---
status: In Progress
estimation: 3
source: owner, 2026-12-30, on a review of ccxp in six points, "535 做" (do the first batch); this task is point 4 and three of the small faults of point 5
description: Closing a task takes its queue row out on every path; task links are right with an SSH host alias; the standup counts merged PRs by the local day; reclaimable and acquire give one judgment
claimed_by: cc1-9f320372:f2457942f918a872
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-324379: queue rows, task links, the standup day and the claim judgment

## Problem

- **Type**: bug (four faults from one review; all mend, none changes how ccxp is used)
- **The queue is not right**: `dev/TODO/queue.md` on main has 45 rows, 16 of them for tasks that are closed or gone, and the open task T20261221-316289 has no row
- **A broken task link with an SSH host alias**: `_taskid/url.sh` strips the remote only up to `github.com`, so `git@github-alias:owner/repo.git` goes into the link whole
- **The standup counts the wrong day**: `ccxp/scripts/standup-data.sh` asks for `merged:>=DAY merged:<DAY`, which GitHub reads in UTC, so PRs merged late in a Central Time evening fall out
- **Two judgments of one claim**: `task_claim.sh reclaimable <id>` says `reclaimable`, then plain `acquire <id>` answers `claimed:` (exit 3) and wants `--force`, against `task/verbs/claim.md` section 1

## Done

- Every path that closes or parks a task removes its row in the same commit, every path that files one adds a row, a CI check names the command that mends drift, and the present queue is right
- One function derives owner/repo from a remote; a remote that is not GitHub never becomes a github.com link
- Date-ranged searches use the local day of `_date/date.sh`, right on both clock-change days
- `acquire` succeeds on another holder's claim only when `reclaimable` says so at that moment; a live claim and a person's claim stay refused
