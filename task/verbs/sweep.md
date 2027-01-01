# `/task sweep` — sync the queue and prune the backlog

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Queue format and metadata: [`../backlog.md`](../backlog.md).

## Argument

None. `sweep` works the repo this session acts on (the cwd repo unless `/repo switch` or `/autopilot on` named another; see the Active repo note below): it claims and writes there, in a worktree.

## Workflow

**Active repo (`/repo switch`).** `/task sweep` acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `WORK=$(bash <skills-root>/_repos/active.sh work-root sweep-$(date +%Y%m%d) sweep [--repo <path|name>])`: its own worktree of that repo (`_worktree/self-isolate.sh`), never its working tree; `.` means the cwd repo and nothing changes. **Wrong-repo guard (T20261217-350760):** with the cwd inside another git repo, `work-root` without `--repo` refuses (exit 7, nothing created, both repos named): pass the repo you mean (`--repo <path|name>`; a job in its own clone passes its clone), or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md). Release the worktree after landing.

Clean up the TODO backlog: sync the queue, fix stale blockers, then prune. Unlike `list`/`next` (which only report), `sweep` modifies files. **Phases 1, 2, and Phase 3's auto-close step all act without asking** — they're mechanical (membership sync, stale-blocker resolution, ordering) or unambiguous (a task already marked `Done`, or already pointed at its superseding task). The **only** point where `sweep` stops and asks is Phase 3's Park recommendation — a move between `dev/TODO/` and `dev/PARKING/` is a judgment call about whether work is still worth tracking, so it always gets user sign-off first.

The mechanical parts are `bash <skills-root>/task/scripts/todo-sweep.sh` (writes nothing but the `apply` calls, never commits):

```bash
bash <skills-root>/task/scripts/todo-sweep.sh plan [--root DIR]
bash <skills-root>/task/scripts/todo-sweep.sh apply --phase 1|2|3a [--root DIR] [--dry-run] [--supersede ID:COVERING]...
```

`plan` orders dependencies from `depends_on:` and prints TSV findings (`ADD`, `REMOVE`, `DEPDROP`, `ORDER_VIOLATION`, `CLOSE_DONE`, `SUPERSEDE_CANDIDATE`), exit 3 when there are none. Each `apply` re-plans from the current files; exit 0 = changed, 3 = nothing to do (fine, continue), 4 = unexpected input (missing queue, duplicate id, a cycle, an existing journal target — nothing moved; report it, do not work around it), 2 = usage. Report each printed line. Re-run `plan` at the end: it must exit 3 apart from judgment items.

### Phase 1: Sync `queue.md` with `dev/TODO/`

`apply --phase 1`: append every `dev/TODO/*.md` task missing from `queue.md` (title from the H1) and remove every queue line with no matching file (closed/parked by any means). Pure membership sync — it never reorders an existing line.

### Phase 2: Drop satisfied dependencies + enforce dependency ordering

`apply --phase 2`, fully automatic:

- Satisfied `depends_on` (`DEPDROP`): an entry whose task left `dev/TODO/` is dropped (the key goes when none is left, the `## Dependencies` line is struck); one in `dev/PARKING/` stays. Status is never rewritten.
- Broken order: a blocker queued behind its dependant moves immediately ahead of it (`/task queue T<blocker> before T<dependant>`, never to the absolute front); blockers of one task keep their relative order, giving a topological order.

### Phase 3: Prune the backlog

**Goal: keep the backlog actionable — auto-close finished/superseded work, ask before parking anything blocked or stale.** No task merging: two related tasks stay two tasks.

**Step A — auto-close (no approval needed).** `plan` lists `CLOSE_DONE` (`status: Done` still in `dev/TODO/`) and `SUPERSEDE_CANDIDATE` (a task whose body says "superseded/absorbed by T{id}"; the script only finds that explicit cross-reference, with its evidence line). Read each candidate's evidence and confirm it really means this task is covered (or that the work is already done — that judgment is yours, the script never makes it). Then run `apply --phase 3a [--supersede ID:COVERING]...` listing only the confirmed candidates: it adds `## Closed (YYYY-MM-DD)` ("marked Done" / "superseded by T{id}"), `git mv`s the file to `dev/JOURNAL/yyyy-mm-dd-{file}` and drops its queue line. Git history makes every move revertable, so no approval gate. Work already done with no explicit cross-reference is closed by hand the same way.

**Step B — ask before parking (not scripted).**

1. Score remaining tasks for park-worthiness:
   - **Blocked indefinitely**: blocked by an external dependency (upstream team, infrastructure) with no ETA.
   - **Revisit**: already in legacy `Revisit` status — belongs in the parking lot, not active backlog.

2. Present candidates in a table (`| ID | Title | Signal | Recommendation |`); Recommendation is always **Park** — move to `dev/PARKING/`.

3. **Ask the user for approval** before acting; the user may override individual recommendations. This is the one step in `sweep` that always waits for a human.

4. Apply the approved list: `bash <skills-root>/task/scripts/todo-sweep.sh park [--dry-run] T{id}:"{reason}" ...` sets `status: Parked`, adds `## Parked (YYYY-MM-DD)` with the reason, `git mv`s the file to `dev/PARKING/` and removes its `queue.md` line (exit 3 = nothing to do, 4 = unknown id / target exists, nothing parked). It only applies what you pass it; then run `bash <skills-root>/_taskid/epic-links.sh sync` + `git add dev/EPICS` — all in one commit.
5. Show final summary: queue sync (Phase 1) + blockers fixed (Phase 2) + tasks auto-closed (Step A) + tasks parked (Step B) + remaining open count + parking lot count.

### Parking Lot (`dev/PARKING/`)

Parked tasks live in `dev/PARKING/*.md` — same format as TODO files but not competing for attention, and not in `queue.md`. New work should use parking-lot semantics instead of the old `Revisit` status. If a task is still marked `Revisit` in `dev/TODO/`, treat that as a legacy status that `/task sweep` should migrate into `dev/PARKING/`; no new task should remain in `dev/TODO/` as `Revisit`.

- `/task list` shows a `Parking lot: N parked` count at the bottom. Legacy `Revisit` items may still appear in TODO results until `/task sweep` parks them.
- `/task next` should not pick legacy `Revisit` items; they are effectively parked pending migration.
- `/drive` reviews one parked task after completing each TODO item (see drive skill).
- To revive, do it all in one tree (in a clone: `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire T{id} revive)` first): `git mv dev/PARKING/{file} dev/TODO/{file}`, update status to `Open` or `Design`, then `/task queue T{id} --no-isolate` from that tree. `stage.sh` lists both paths in `UNTRACKED=`, so the move and the queue row land in one commit.
