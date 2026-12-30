---
status: Done
estimation: 3
source: owner, 2026-12-30, on a review of ccxp in six points, "535 做" (do the first batch); this task is point 4 and three of the small faults of point 5
description: Closing a task takes its queue row out on every path; task links are right with an SSH host alias; the standup counts merged PRs by the local day; reclaimable and acquire give one judgment
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-324379: queue rows, task links, the standup day and the claim judgment

Design approved in-conversation 2026-12-30 (the owner's "535 做" on the review; no separate design PR).

## TLDR

- **Type**: bug (four faults from one review; all mend, none changes how ccxp is used)
- **Problem**: the queue keeps rows of closed tasks, an SSH host alias breaks task links, the standup counts merged PRs by the UTC day, and `acquire` refuses a claim `reclaimable` calls stale
- **Solution**: one place each: `close-move.sh` and the other closing paths strike the row (CI checks it), `_gh/remote-url.sh` reads remotes, `_date/date.sh midnight` gives the day's ends, plain `acquire` calls the same judgment as `reclaimable`

## Problem

- **The queue is not right** (verified at `b2532eeb`): `dev/TODO/queue.md` had 45 rows, 16 of them for tasks closed or gone, and the open task T20261221-316289 had no row. `bash _queue/queue-check.sh` lists them.
- **A broken task link with an SSH host alias**: `_taskid/url.sh` stripped the remote only up to `github.com`, so `git@<alias>:owner/repo.git` went into the link whole (`tests/remote_url.bats`, `tests/taskid_url.bats`).
- **The standup counted the wrong day**: `ccxp/scripts/standup-data.sh` asked for `merged:>=DAY merged:<DAY`, which GitHub reads in UTC; on 2026-12-29 it missed twelve PRs merged in the Central Time evening.
- **Two judgments of one claim**: `task_claim.sh reclaimable <id>` said `reclaimable`, plain `acquire <id>` then answered `claimed:` (exit 3) and wanted `--force`, against `task/verbs/claim.md` section 1.

## Context

- The queue is read by `/task next`, `/task list` and the HUD; a stale row can put a closed task in the #1 slot until somebody runs `/task sweep`.
- These scripts run in other repos too: a check here must not fail a PR for drift already on `main`, and a missing `queue.md` is not a fault.
- The link fault shows wherever a clone's origin uses an entry of `~/.ssh/config`.

## Root cause

- **Queue, closing side**: `drive/scripts/close-move.sh`, the `/drive` close path since `d3529e99` (2026-12-11), never touched `queue.md`, and no `/drive` step said to strike the row. Rows left only when a session struck by hand or ran `/task sweep` (oversight).
- **Queue, filing side**: T20261221-316289 was filed by hand (`323c4b78`) with the task file only; `lifecycle.md`'s creating steps never named the queue, and `/retro` Phase 4 files tasks without a row. `/task new` does add one.
- **Link**: `taskid-repo-slug` assumed the host is spelled `github.com` since the first public release (`5afe8358`); ten other readers of `remote get-url` each had a pattern of their own.
- **Day**: `standup-data.sh` has sent bare dates since it was written (`1c0e947e`, 2026-10-30) (oversight: the dates were local, the search is UTC).
- **Claim**: `reclaimable` was built for the sweep and the pre-claim gate; `_tc_acquire_inner` never called it, so only the prose joined the two.

## Solution

- **Queue**
  - `close-move.sh`, `retro/scripts/journal-sweep.sh` and `todo-sweep.sh` (close and park) strike the row and stage `queue.md`; `verify-close.sh` fails a close that left it (`FAIL queue:`).
  - Filing prose (`lifecycle.md`, the guidelines template, `/retro`, `/pr address`, `/memory distill`, `/task sweep` revive) adds the row in the same commit.
  - New `_queue/queue-check.sh`, job `queue-rows` in `repo-checks.yml`: stale row or open task with no row. With `--base` only what the branch adds fails; older drift is a warning. The message prints the mending command.
  - The present queue mended with that command (order of the rows that stay unchanged).
  - Rejected: a hook that rewrites `queue.md` on commit (writes behind the session's back, and each repo would need it); deriving the queue from task files (loses the hand-set order).
- **Links**
  - New `_gh/remote-url.sh`: slug, path, host and "is this GitHub" for https, `ssh://`, `git@host:`, alias hosts, `.git`, trailing slash. An alias counts as GitHub only when `ssh -G <host>` (offline) resolves it to `github.com` or `ssh.github.com`.
  - A remote that is not GitHub renders a bare task id, never a guessed github.com link.
  - Rejected: treating any dotless host as GitHub (turns a private server's remote into a wrong public link).
  - Left as they are: `lint_identifiers.py` (identity only, runs standalone), `_gh/go/slug.go` (compiled account picker).
- **Local day**
  - New verbs `date.sh midnight [DATE]` and `local-day INSTANT`; the standup asks `merged:>=<local midnight with offset> merged:<<next one>`; nightly runs, attribution, `retro` metrics and the retro scripts' default "today" use the local day too.
  - Rejected: `TZ` inside each script (the offset differs on each side of a clock change, so each end needs its own).
- **Claim**
  - Plain `acquire` on another's claim calls `_tc_reclaimable` and takes it only on `reclaimable`; `claimed_takeover_from` is recorded; output `taken-over:<holder>`.
  - Read, judgment and write run under a per-file lock in the git directory; a holder that changed during the run is refused. Across clones the merge on `claimed_by:` still arbitrates.
  - Rejected: making `reclaimable` stricter instead (the sweep and `preflight.sh` already act on it, and `claim.md` promises plain `acquire`).

## Repo file references

| File | What |
|---|---|
| `drive/scripts/close-move.sh`, `drive/scripts/verify-close.sh` | strike and check the row |
| `_queue/queue-check.sh`, `.github/workflows/repo-checks.yml` | the CI check |
| `_gh/remote-url.sh`, `_taskid/url.sh` | one reader of remotes |
| `_date/date.sh`, `ccxp/scripts/standup-data.sh` | local-day searches |
| `_session/task_claim.sh` | one claim judgment |

## Test plan

- [x] `tests/queue_check.bats`, `tests/drive_close_move.bats`, `tests/retro_journal_sweep.bats`, `tests/todo_sweep.bats`: red first, then green
- [x] `tests/remote_url.bats`, `tests/taskid_url.bats`, `tests/file_ref.bats`, `tests/taskid_in_this_repo.bats`, `tests/quality_probe.bats`, `repo-conventions/scripts/test_lint_refs.py`
- [x] `tests/date_lib.bats` (both Chicago clock changes, a skipped midnight), `tests/ccxp_standup.bats`, `tests/retro_window_metrics.bats`, `tests/attribution.bats`
- [x] `tests/task_claim_reclaim.bats` (two sessions at once, live claim, person's name, two branches collide at merge), `tests/task_claim.bats`
- Tests changed because they pinned a fault: `tests/ipm.bats` (a non-GitHub `ssh://` host expected a github.com link; the alias test now stubs `ssh`), `tests/task_claim.bats` (two "refused" tests now say the holder is live; they refused a claim `reclaimable` called stale)

## Done criteria

- [x] Every closing and parking path strikes the row in the same commit: `tests/drive_close_move.bats`, `tests/retro_journal_sweep.bats`, `tests/todo_sweep.bats`
- [x] CI fails on a new stale or missing row, names the mending command, and only warns on drift already on the base: `tests/queue_check.bats`
- [x] The present queue passes: `bash _queue/queue-check.sh`
- [x] One function derives owner/repo; a non-GitHub remote gives no github.com link: `tests/remote_url.bats`, `tests/taskid_url.bats`
- [x] Searches use the local day, right on both clock-change days: `tests/date_lib.bats`, `tests/ccxp_standup.bats`
- [x] `acquire` and `reclaimable` agree; live and human claims stay refused; two at once give one winner: `tests/task_claim_reclaim.bats`

## Closed (2026-12-30)

- Shipped in the PR of branch `t20261230-324379-queue-link-day-claim-2`; filing was PR #923, the claim PR #925.
- All Done criteria met; each is mapped to a test above. 108 related bats files, run one at a time, passed.
- An independent review of the diff found four faults (non-ASCII task file names in the queue check, a takeover judged from the wrong repo, two claim tests calling `gh`, an unstaged queue line in `park`); all mended with tests.
- The close of T20261230-420751, made while this task ran, again left its row: the fault this task mends. Its row is gone with this PR.
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc,design_score): totals over the 62 touched files against a smaller earlier set; no file had more shellcheck warnings than on main at the check, and the growth in lines is tests and the new check and remote reader.
- No follow-up tasks filed. No version bump, tag or release (waits for the owner's word).

## Skills invoked

- ccxp-skills:task (new), ccxp-skills:drive, ccxp-skills:pr
