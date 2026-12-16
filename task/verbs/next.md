# `/task next` — the top 3 tasks worth looking at

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Queue format and metadata: [`../backlog.md`](../backlog.md).

## Argument

`[--skip-gated | --check | --ids | --tier | --exclude | --here | --when <W>]` — none shows the top 3 non-done, non-peer-claimed tasks off the queue (does not check blocked-by/lint-frozen: that is `sweep`'s job). `--skip-gated` also skips gated tasks (`Blocked by`); `--check` prints nothing and exits 0 when something would be listed, 1 when not; `/drive` auto-pick and `/autopilot` use both.

## Active repo (`/repo switch`)

`list` and `next` (with every flag, including `--skip-gated`, `--check`, `--ids`, `--tier` and `--exclude`, which `/drive` and `/autopilot` call) read the backlog of the repo this session acts on (`active-resolve` in `_repos/active.sh`: the session record, never another session's pointer file; stderr names it), else the current repo. When that is another repo they read its `origin/<default>` (a `git archive` snapshot, so uncommitted edits in that clone are invisible; no `origin` ref means its working tree, said on stderr). `TODO_QUEUE_DIR` overrides it. `sweep` and the other mutating verbs work in a worktree (see `stage.md`).

## Workflow

`next` also takes `--here` and `--when <W>`, filters only: the pick is still the first match in queue order. Tasks due today show first under "Due today", informational. `type: event` is never picked.

**Goal: quickly surface the top 3 lines of the queue worth looking at (fits
one page).** The queue's order already encodes priority; this workflow only
skips entries that are pure noise to show (already finished, or owned by
someone else right now). Everything else — a `Blocked by T{id}` status, a
lint-frozen frontmatter — is shown as-is, status and all, rather than
silently filtered. If the top 3 turn out to be mostly non-actionable, that's
a signal to run `/task sweep` (which does the deeper analysis: fixing stale
blockers, enforcing blocker order, pruning), not something this workflow
tries to work around itself.

Run `bash <skills-root>/task/scripts/todo-next.sh` and print its output verbatim — the
skip logic and claim-state check are fully deterministic (no judgment
involved), so this costs no model call. One line is
explicitly **not** ported to the script and stays a judgment call for
whoever reads the top pick's file: step 4's "the next concrete action to
move it forward, if evident from the file" — that requires interpreting
free-form task-body prose. The algorithm below is what the script
implements; it stays documented here for a human reading this skill.

1. Read `dev/TODO/queue.md` for order — this is the walk order, top to bottom. Do not re-sort it by deadline, estimation, or anything else; if the order is wrong, that's a `/task top`/`/task stage`/hand-edit problem, not something this workflow second-guesses.
2. **Walk the queue top to bottom, skipping only**:
   - `Done`, legacy `Revisit`/`Parked` — finished or not active backlog, never useful as "next" work.
   - **By default (peer mode; disable with `CCXP_PEER_MODE=0`)** tasks **claimed by another live session**: read the frontmatter `claimed_by:` (`bash <skills-root>/_session/task_claim.sh read <id>`) — if it is non-empty and not this session's id (`task_claim.sh claimant-id`), skip it *unless* `task_claim.sh reclaimable <id>` reports `reclaimable` (a stale claim — no open PR, no commits in N days). This keeps the recommendation off tickets another peer is actively driving. With `CCXP_PEER_MODE=0`: no claim filtering.
   - Nothing else is checked here — no dependency-graph walk, no lint-frozen probe. A task with `status: Blocked by T{id}` or one `/drive` would refuse to claim (lint-frozen frontmatter, e.g. the [T20260626-353630] schema-fork class) still counts toward the 3; its status column says so.
3. Collect the first 3 tasks that survive the skips above, in queue order.
4. Present the top 3 with:
   - What the task is, and its **queue position** (e.g. "#3 of 42")
   - Current status verbatim, including a `Blocked by T{id}` prefix if present — don't resolve it, just show it
   - **Deadline** if set, and **Scheduled** (≥ this Monday = landed in the active iteration at a past IPM)
   - **Claim status** (unclaimed / claimed by this session / reclaimable stale peer claim)
   - **Unblocks:** the tasks whose `depends_on` names this task, derived by `todo-dependants` (e.g. "Unblocks: T20260320-000029, T20260320-000045"); a legacy `blocks:` line is merged in with a warning
   - The next concrete action to move it forward, if evident from the file
5. If any of the 3 are `Blocked by` an open task, call that out plainly and point at `/task sweep` rather than trying to interpret it further.

### P0 escape hatch

A true P0 — production down, customer-blocked, security incident — preempts the queue entirely and doesn't wait for `/task top`/IPM ceremony. P0s come through the Slack escalation protocol (`#acme-dev-notifications` with explicit human ack), not the normal task flow. Anything less than P0 — including newly-noticed deadline pressure — should go through `/task top` (immediate) or `/task stage` + the next IPM (routine). If the escape hatch is invoked more than once a week, that's a signal something structural is off; surface it in the Friday retro.
