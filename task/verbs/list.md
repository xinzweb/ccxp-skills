# `/task list` — show open tasks in queue order

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Queue format and metadata: [`../backlog.md`](../backlog.md).

## Argument

`[flags]` — none prints the queue-order table (reports stale blockers and queue/`dev/TODO/` drift but modifies nothing); the dimension flags are under "`list` dimension flags".

With `--hub` among the arguments, go to "`list --hub`" below and skip the rest.

## `list --hub` — cross-repo view of a hub's member repos

`--hub [<path>] [--worktree] [--json] [--limit N]`, read-only. Run `bash <skills-root>/task/scripts/todo-hub.sh [--hub <path>] [--worktree] [--json] [--limit N]` and print its output verbatim: pins first, then ascending id. A `--hub` with no path after it only picks this view and is not passed to the script; `--hub <path>` names the hub repo. Format and rules: [`task/hub.md`](../hub.md).

## Active repo (`/repo switch`)

`list` and `next` (with every flag, including `--skip-gated`, `--check`, `--ids`, `--tier` and `--exclude`, which `/drive` and `/autopilot` call) read the backlog of the repo this session acts on (`active-resolve` in `_repos/active.sh`: the session record, never another session's pointer file; stderr names it), else the current repo. When that is another repo they read its `origin/<default>` (a `git archive` snapshot, so uncommitted edits in that clone are invisible; no `origin` ref means its working tree, said on stderr). `TODO_QUEUE_DIR` overrides it. `sweep` and the other mutating verbs work in a worktree (see `queue.md`).

## Workflow

Run `bash <skills-root>/task/scripts/todo-list.sh` and print its output verbatim — this
is a fully deterministic read of `queue.md` + task frontmatter (no
judgment involved), so it costs no model call. The
algorithm below is what the script implements; it stays documented here
for `sweep`'s own reuse (Phase 2/3 share the same drift/stale-blocker
checks) and for a human reading this skill — don't re-derive it by hand.

1. Read `dev/TODO/queue.md` for order.
2. For each listed ID, read its `dev/TODO/T{id}-*.md`: title, Status, Estimation, `scheduled`, `claimed_by`.
3. **Detect drift** (report, don't fix — that's `sweep`'s job):
   - Any `dev/TODO/*.md` file whose ID isn't in `queue.md` — report as "N untracked task(s) not in queue.md: … — run `/task sweep`."
   - Any `queue.md` line whose ID has no matching `dev/TODO/*.md` file — report as "N stale queue entr(y/ies): … — run `/task sweep`."
4. **Detect stale blockers:**
   - Scan dependency sections (e.g. `## Dependencies`) for references to T{id} tasks no longer in `dev/TODO/`.
   - **Report** stale blockers in a summary after the table (e.g. "T154460 depends on T336273 which is now in JOURNAL — run `/task sweep` to update").
5. Present a table **in queue order** (top of `queue.md` first — this is the priority order, not a computed sort) with these columns:
   - `Deadline` — `YYYY-MM-DD` if set, blank otherwise; mark past-deadline rows with `⚠`
   - `Scheduled` — the raw `scheduled` date if set, blank otherwise; append `✓` when it's ≥ this week's Monday (landed in the active iteration at a past IPM commit)
   - `Claimed` — blank if unclaimed, `mine` if `claimed_by` matches this session's id (`task_claim.sh claimant-id`), otherwise the raw `claimed_by` value (a peer claim — this is a report, not a filter, so peer claims still show up here even though `next` would exclude them)

```
| # | ID | Title | Status | Est | Deadline | Scheduled | Claimed |
|---|----|-------|--------|-----|----------|-----------|---------|
```

(`#` is the 1-based queue position — makes "move this to #1" via `/task queue T<id> top` concrete.)

6. Show counts: total, by status, and: `N committed to active iteration` / `N claimed (M mine, K by peers)`
7. Count files in `dev/PARKING/*.md` and show: `Parking lot: N parked`

### `list` dimension flags

`--when today|tomorrow|week|overdue|<date>`, `--place`, `--here`, `--person`, `--waiting-on <alias|any>` (matches a `person:<alias>` entry of `depends_on:`), `--type`, `--group-by when|place|person|type`, `--json`, `--all` run `task/scripts/task-query.sh` (read-only, queue order, flags in its header). With none, the table is unchanged.
