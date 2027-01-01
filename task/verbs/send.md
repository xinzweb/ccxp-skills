# `/task send` — move a task file to another repo

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Move a task file — and its `dev/TODO/queue.md` entry — from the current
repo's `dev/TODO/` to another repo's, landing the destination first and
removing the source second (see `## Solution`
of the design task for full rationale). Distilled from
T20260827-420045's by-hand migration (3 tasks, `hub-repo` → `ccxp-skills`).

## Argument

`/task send <task-id> <target-repo> [--dry-run]` — positional, no flag
soup beyond the one optional preview flag. Not `/migrate`, which runs the data
steps a plugin update needs. The script and its branch names keep the older word
(`migrate.sh`, `t<id>-migrate-in`).

- `<task-id>`: a `T<id>` that resolves to exactly one `dev/TODO/T<id>-*.md`
  in the **current working repo** (found via `bash <skills-root>/_taskid/in-this-repo.sh
  <id>`, same as `/task queue`/`/drive`).
- `<target-repo>`: a local sibling directory path, a registry name or alias
  (`/repo list`, matched by `repo-resolve`), or a
  `Synx-Data-Labs/<repo>` slug (resolved to a clone URL via `gh repo view
  --json url`). **Never read from the task's own `target-repo:` frontmatter
  field** — that field can go stale across a repo split (T20260827-420045's
  3 files all pointed at the wrong repo by the time they were migrated). The
  caller re-verifies the current-correct destination and supplies it
  explicitly.
- `--dry-run`: runs the resolve/clone/collision-check/blocking-check steps
  against the real clones, then prints the two diffs that would be
  committed (target addition, source removal) and exits — no branch, no
  push, no PR, no mutation of either remote.

## Workflow

**Active repo (`/repo switch`).** `/task send` acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `WORK=$(bash <skills-root>/_repos/active.sh work-root T<id> migrate [--repo <path|name>])`: its own worktree of that repo (`_worktree/self-isolate.sh`), never its working tree; `.` means the cwd repo and nothing changes. **Wrong-repo guard (T20261217-350760):** with the cwd inside another git repo, `work-root` without `--repo` refuses (exit 7, nothing created, both repos named): pass the repo you mean (`--repo <path|name>`; a job in its own clone passes its clone), or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md). Release the worktree after landing.

1. **Resolve source and target.** Confirm `dev/TODO/T<id>-*.md` exists in
   the current repo (hard-fail with the same diagnosis `/task queue` uses
   otherwise). Resolve `<target-repo>` to a clone URL.
2. **Clone both fresh under `/tmp/`** — never the caller's interactive
   sibling clones (`/drive` Phase 1.5's ephemeral-clone pattern; mutating an
   interactive clone directly hit a hard block during the worked example).
3. **Collision-check** the id against target's
   `dev/{TODO,PARKING,JOURNAL}/` (`mt-collision-check` in `<skills-root>/task/scripts/migrate.sh`
   — mirrors `_taskid/new.sh --check`'s loop). Should never collide (IDs are
   timestamp-random) — hard-fail loudly if it does.
4. **Dependency check** (`mt-blocking-check`): hard-fail if another
   source-repo task's `depends_on:` names this task — per
   `lifecycle.md`'s "Blocking: Bidirectional Links" cascade invariant. A
   human resolves the relationship first; this skill doesn't guess. A
   leftover `blocks:` line on the task only warns (nothing reads it any
   more): run `todo-deps.sh migrate` first.
5. **Claimed-task guard**: hard-fail if `claimed_by:` is non-empty — release
   the claim before migrating, don't silently carry or drop it.
6. **Land the destination first** (add before remove — a task existing in
   both repos briefly is safe; existing in neither is not): copy the file
   into target's `dev/TODO/`, strip `target-repo:`/`target-path:`, run
   target's `repo-conventions/scripts/lint_tasks.py --changed <file>` if
   present, run `repo-conventions/scripts/lint_identifiers.py --changed
   <file> --fix` (T20260919-231319 — genericize a known internal identifier
   in the staged copy, or refuse outright when a hit has no safe
   replacement), insert into target's `queue.md` via `mt-queue-insert` —
   append, unless a task **already in the target queue** has this task in
   its `depends_on:` (`mt-target-blocked-by`), in which case insert
   immediately before it. (The task becomes someone else's blocker only once
   it lands in the target queue.) Branch `t<id>-migrate-in`,
   commit, push, open PR, drive to merge via `/pr address`.

   **Implementation note**: `<skills-root>/task/scripts/migrate.sh` does the live landing
   (`mt-land-destination`) as well as `--dry-run`:
   - Clones the target's `origin` into a fresh `/tmp` dir (the local target
     clone is read only for its origin URL), pushes `t<id>-migrate-in`, opens
     the PR with `gh`, prints its URL. Step 7 stays with the caller.
   - Exit codes: 5 collision, 9 identifier refusal, 10 no origin or clone
     failure, 11 branch already on origin, 12 `lint_tasks.py` or secret-gate rejection,
     13 push or PR failure.
   - Tests: `tests/migrate_task.bats` (bare-repo origin, mocked `gh`).
7. **Then remove from source**: `git mv` the file to
   `dev/JOURNAL/<today>-T<id>-<slug>.md`, set `status: Done` (matching
   `lifecycle.md`'s Status Flow enum — no `Closed` value exists), stamp
   `scheduled:` to the JOURNAL-date's Monday if empty, add a
   `## Migrated (<date>)` section linking the new location. Remove its
   `queue.md` row in the same commit (`_queue/queue.sh remove dev/TODO/queue.md T<id>`). Branch `t<id>-migrate-out`, commit, push, open PR,
   drive to merge via `/pr address`.
8. If step 6's PR fails to merge, stop before step 7 — source is untouched,
   safe to retry or abort.
9. Clean up both ephemeral clones (`trap EXIT`).

## Important Notes

- **Sequential, not atomic.** These are independent git repos — no
  cross-repo transaction exists. Add-then-remove is the safe ordering;
  remove-then-add risks losing the task if the destination PR fails.
- **`--dry-run` is the regression-check mechanism**, not a general preview
  toy — it's what validates this skill against T20260827-420045's
  already-merged diffs (PR #28 of the archived org repo, [#564](https://github.com/your-org/hub-repo/pull/564))
  without re-migrating anything.
- **Pure logic lives in `<skills-root>/task/scripts/migrate.sh`**, sourceable and BATS-tested
  (`tests/migrate_task.bats`, repo root): frontmatter get/delete, the
  collision check, the bidirectional-blocking check, and the
  queue wrapper `mt-queue-insert` (delegates to the shared
  `_queue/queue.sh`, the same implementation `/task queue`
  and `/task sweep` use). The live push/PR-opening
  path is integration surface, not unit-tested — same convention as
  `_session/task_claim.sh`'s thin `gh`/git I/O wrappers.
