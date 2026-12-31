> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Make sure one or more tasks are in `dev/TODO/queue.md` — the ordered priority
queue `/task list` reads. `/task stage` never reorders an *already-queued* task; it
only adds tasks that are missing — **but a newly-added task that blocks an
existing queued task is inserted immediately before it**, not appended to
the end (see step 1). Appending a blocker behind what it blocks would be a
topologically broken queue from the moment it's created, not a legitimate
priority call — the same principle `/task sweep`'s blocker-ordering
enforcement applies to existing entries. To move an already-queued task
that *doesn't* block anything specific, use `/task top` instead.

## Argument

One or more `T<id>`s, space-separated. Each must match an existing file
`dev/TODO/T<id>-*.md` in the current working repo (the same repo whose
`dev/TODO/queue.md` will be updated).

**Active repo (`/repo switch`).** The queue changed is the one of the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). Bare `stage.sh --dry-run` previews its `origin/<default>`. A real run in the cwd repo is unchanged. When the session acts on another repo (the cwd is outside any git repo, or `--repo <path|name>` names it), `stage.sh` opens its own worktree of that repo (`active-work-root`: `_worktree/self-isolate.sh`, branch `t<id>-queue-stage-<timestamp>` off a freshly fetched `origin/<default>`, one worktree per run), edits `queue.md` there and prints the path: commit and land it from there (`/pr land`), then release the worktree. It never edits the other clone's working tree and never needs a `cd` or a checkout. `--repo` takes a path or a registry name; the cwd repo, a repo without origin and a path that already is a linked worktree are used as given. **Wrong-repo guard (T20261217-350760).** With the cwd inside another git repo and no `--repo`, a real run is refused (exit 7, nothing created; the message names both repos): pass `--repo <path|name>` or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md).

## Behavior

**Self-isolation (not `--dry-run`).** Run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire $(date +%Y%m%d%H%M%S) stage)` and run everything from `$WORK` (absolute paths; never fall back to this clone); first move (`mv`, not a copy: a second copy left behind makes the next `git pull` here abort) any untracked task file named in the arguments into `$WORK/dev/TODO/`; strip `--no-isolate` from the arguments first; after the merge `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. `/drive` and `/task new` pass `--no-isolate`.

### 1. Run the script

```bash
bash <skills-root>/task/scripts/stage.sh [--dry-run] T<id> [T<id> ...]
```

`stage.sh` is `<skills-root>/_queue/queue-op.sh stage` (unit-tested in `tests/queue_op.bats`); do not re-derive its logic. In order, it:

1. **Resolves** every id to exactly one `dev/TODO/T<id>-*.md` before touching `queue.md`. A zero-match id hard-stops (exit 1) after `_taskid/in-this-repo.sh` prints its diagnosis: exit 3 there means closed in this repo's `dev/JOURNAL` ("file a new task instead"), 1/2 means the file lives in another clone (stage it from *that* clone), 0 means it sits in `dev/PARKING`, which `/task stage` does not queue.
2. **Checks membership** for each id, in the order given, against the queue as updated so far. Already listed: no-op, its position is reported.
3. **Places** a missing id through `_queue/queue.sh` (never hand-edit the lines; a missing `queue.md` is created with a header). If it blocks an already-queued task (a queued task whose `depends_on:` names it, derived by `todo-dependants`) it is inserted immediately before the frontmost such task, so a blocker is never appended behind what it blocks; otherwise it is appended. Title is the task's `# T<id>: <title>` heading (slug if absent).

Stdout is the confirmation block, then `CHANGED=0|1` and `UNTRACKED=<paths>` (task files HEAD does not hold there: one `/task new` just created, or a revived parked task with the path it left). Exit: 0 something was added, 1 unresolvable id (nothing written), 2 usage, 3 everything was already queued (no-op). Judgment stays here: whether the task belongs in the queue at all.

### 2. Commit, push, and merge — only if something actually changed

If the script exited 3 (every `T<id>` already queued), skip straight to step 3 (nothing to land). Otherwise:

```bash
BRANCH="docs/stage-$(date +%Y%m%d-%H%M%S)"
git checkout -b "$BRANCH"
# Pass every path in the script's UNTRACKED= line as an extra path, so a new task file
# (/task new) or a revived one (both its paths) lands with its queue row.
bash <skills-root>/_gh/land.sh --branch "$BRANCH" --message "docs(queue): stage T<id> [T<id> ...]" \
  --title "docs(queue): stage T<id>" --body "Queue staging." -- dev/TODO/queue.md [dev/TODO/T<id>-*.md ...]
```

Then drive the PR to merge with `/pr address <number>`. This is a pure
`queue.md` append (plus, in the untracked case above, the one new task file
that's the subject of this staging call) — lifecycle bookkeeping, not a
code change — so it auto-merges under the pure status-change carve-out in
`dev/branch-merge-policy.md` once the standard gates pass. After merge:
`bash <skills-root>/drive/scripts/post-merge.sh`, delete the local branch.

- **Batch staging** (several `T<id>`s in one invocation): ONE commit / ONE PR for the whole batch.
- **Scope discipline**: `git add` only `dev/TODO/queue.md` and — only when
  newly-untracked — the exact task file(s) named in this invocation's
  `T<id>` arguments. Every other working-tree change stays behind untouched.
- **No-network fallback**: if push/PR fails (offline, auth), report it and leave the working-tree change in place — say so explicitly in the summary.

### 3. Echo confirmation

Show the script's per-id lines (`already at position N of M — no change`, `appended at position ...`, `inserted at position ..., immediately before T<blockedId> (it blocks T<blockedId>)`) and add `Landed: PR #<n> merged` (or `nothing to land — all already queued`).

## What this skill does NOT do

- **Does not reorder an already-queued task.** If `T<id>` is already in `queue.md`, staging it again is a no-op regardless of any blocks-relationship — `/task stage` only decides *placement* at insertion time, once. To fix a blocker that's already queued but ranked behind what it blocks, that's `/task top --before` (or let the next `/task sweep` catch it).
- **Does not chase indirect/transitive blocking.** If `T<id>` blocks `T<X>` which blocks `T<Y>`, `/task stage` only looks at `T<id>`'s direct relationship — it inserts before `T<X>`, not before `T<Y>`. Transitive chains are `/task sweep`'s job (it re-checks every task on every run).
- **Does not write `scheduled:`.** That field is stamped only at IPM commit time (`/ccxp` Phase 2a), for whichever tasks the IPM actually picks off the top of the queue — staging membership and iteration-scheduling are separate concerns.
- **Does not bundle unrelated working-tree changes.** The staging commit adds only `dev/TODO/queue.md` and, when applicable, the exact newly-untracked `T<id>` task file(s) this invocation is staging (see step 2) — nothing else in the working tree.

## When NOT to use `/task stage`

- **An already-queued task needs to jump the line** — that's `/task top` (or `/task top --before`), not `/task stage`.
- **P0 / production incidents**: bypass the queue entirely via the Slack escalation P0 escape hatch (see `/task next`, "P0 escape hatch").

## Cross-references

- `/task top` — moves an *already-queued* task; `/task stage` only decides placement once, at first insertion
- `/task bottom` — the back-of-queue mover
- `/task list`, `/task next`, `/task sweep` — `sweep` re-checks blocker ordering on every run (catches what `/task stage` couldn't — transitive chains, blockers added after the fact)
