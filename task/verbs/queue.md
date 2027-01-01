# `/task queue` — put tasks in the queue, or move them

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`dev/TODO/queue.md` is the ordered priority queue `/task list` reads (format: [`../backlog.md`](../backlog.md)). This verb is every change of a task's place in it.

## Argument

`T<id>... [top | bottom | before T<targetId>] [--no-isolate] [--dry-run] [--repo <path|name>]`

| Place | Effect | Script |
|---|---|---|
| none | make sure each id is in the queue; one already there stays where it is | `stage.sh` |
| `top` | move to the front; first-listed wins the very top (`A B C top`: A #1, B #2, C #3) | `top.sh` |
| `bottom` | move to the back; first-listed wins the very bottom (`A B C bottom`: A last, B second to last) | `bottom.sh` |
| `before T<targetId>` | insert the ids, in the order given, immediately ahead of the target's current position | `top.sh` |

- `--before T<id>` means `before T<id>`; with `top` too, `before` wins.
- The old word `top` or `bottom` fixes that place, and `stage` means none: any other place word with it is a usage error (stop and show the argument line). `--before` after the old word `top` is not one.
- No id is a usage error too: stop and show the argument line before touching anything.
- Every id must match a `dev/TODO/T<id>-*.md` of the repo whose queue changes.

## Which place

- **none**: routine additions with no urgency. It appends and does not disturb the order.
- **`top`**: "this is now the most important thing, full stop" (an in-flight task at risk of being buried, a maintainer directive, a newly urgent item that should not wait for the next IPM).
- **`before`**: urgent only relative to one task, most commonly a blocker that must land before what it blocks. Sending it to the front would needlessly bury unrelated higher-priority work, so `/task sweep` uses `before`, never `top`.
- **`bottom`**: "this can wait", a task less important than its position implies (an auto-filed task that landed too high, a nice-to-have). It is not a substitute for deciding a task is wrong or obsolete: park or close that (`/task sweep`).
- Only want to see what is next or last: `/task next`, or read the tail of `queue.md`. Nothing to reorder.
- **P0** (production down, customer blocked, security incident): use the Slack escalation protocol first (`next.md`, "P0 escape hatch"); the queue pages nobody, and moving the task is secondary bookkeeping.

## Hub pin (`--hub`)

`top --hub <repo>:T<id>` (or a bare `T<id>` for the cwd repo) pins that task at rank 1 of the hub's `dev/HUB.md`, by PR: run `bash <skills-root>/pin/scripts/pin.sh top <ref> [--hub-repo <owner/repo>]` and show its output (the PR URL) instead of the steps below. It edits a fresh clone of the hub, never this repo's `queue.md`; see `/pin` (`pin/SKILL.md`) for hub resolution, exit codes and `--before`/`--note`. Only with `top` (`/pin` itself has `--before`, to rank ahead of another pin).

## Which repo

**Active repo (`/repo switch`).** The queue changed is the one of the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). A bare `--dry-run` previews its `origin/<default>`. A real run in the cwd repo is unchanged. When the session acts on another repo (the cwd is outside any git repo, or `--repo <path|name>` names it), the script opens its own worktree of that repo (`active-work-root`: `_worktree/self-isolate.sh`, branch `t<id>-queue-<stage|top|bottom>-<timestamp>` off a freshly fetched `origin/<default>`, one worktree per run), edits `queue.md` there and prints the path: commit and land it from there (`/pr land`), then release the worktree. It never edits the other clone's working tree and never needs a `cd` or a checkout. `--repo` takes a path or a registry name; the cwd repo, a repo without origin and a path that already is a linked worktree are used as given. **Wrong-repo guard (T20261217-350760).** With the cwd inside another git repo and no `--repo`, a real run is refused (exit 7, nothing created; the message names both repos): pass `--repo <path|name>` or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md).

## Behavior

Strip `--no-isolate` from the arguments before any script runs.

### 1. Prepare the tree

**No place.** Self-isolation (not with `--dry-run`): run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire $(date +%Y%m%d%H%M%S) stage)` and run everything from `$WORK` (absolute paths; never fall back to this clone). First move (`mv`, not a copy: a second copy left behind makes the next `git pull` here abort) any untracked task file named in the arguments into `$WORK/dev/TODO/`. After the merge, `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. `/drive` and `/task new` pass `--no-isolate`. The branch is made after the script (step 3).

**`top`, `bottom`, `before`.** Branch off `origin/main` first, not off whatever is checked out: a `/drive` call fires mid-feature-branch and its commits would ride along in the queue PR.

```bash
ORIG_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git fetch origin main -q
BRANCH="docs/<top|bottom>-$(date +%Y%m%d-%H%M%S)"   # before: top
git checkout -b "$BRANCH" origin/main  # fails on conflicting local changes: commit first, retry
```

### 2. Run the script

```bash
bash <skills-root>/task/scripts/stage.sh  [--dry-run] T<id> [T<id> ...]
bash <skills-root>/task/scripts/top.sh    [--dry-run] T<id> [T<id> ...] [--before T<targetId>]
bash <skills-root>/task/scripts/bottom.sh [--dry-run] T<id> [T<id> ...]
```

Each is `<skills-root>/_queue/queue-op.sh <stage|top|bottom>` (unit-tested in `tests/queue_op.bats`); do not re-derive its logic. All of them resolve every id (and the target) to exactly one `dev/TODO/T<id>-*.md` **before touching `queue.md`**: any miss hard-fails (exit 1, nothing written, nothing applied in part), with the diagnosis of `_taskid/in-this-repo.sh`. All write through `_queue/queue.sh` (never hand-edit the lines) and end their stdout with a confirmation block, then `CHANGED=0|1` and `UNTRACKED=<paths>` (task files HEAD does not hold there: one `/task new` just created, or a revived parked task with the path it left).

**`stage.sh`**, in order:

1. Diagnoses a zero-match id: exit 3 of `in-this-repo.sh` means closed in this repo's `dev/JOURNAL` ("file a new task instead"), 1/2 means the file lives in another clone (queue it from *that* clone), 0 means it sits in `dev/PARKING`, which `queue` does not queue.
2. Checks membership for each id, in the order given, against the queue as updated so far. Already listed: no-op, its position is reported.
3. Places a missing id (a missing `queue.md` is created with a header). If it blocks an already-queued task (a queued task whose `depends_on:` names it, derived by `todo-dependants`) it is inserted immediately before the frontmost such task, so a blocker is never appended behind what it blocks; otherwise it is appended. Title is the task's `# T<id>: <title>` heading (slug if absent).

Exit: 0 something was added, 1 unresolvable id, 2 usage, 3 everything was already queued. Judgment stays here: whether the task belongs in the queue at all.

**`top.sh`** (`top` and `before`):

1. In `before` mode the target must already be queued (queue it first, or drop `before`).
2. Expands blockers in both modes: each id becomes `[deepest-blocker, ..., immediate-blocker, id]` by following the task's `depends_on:` ids (all of them), never `related:`. A blocker with no file in `dev/TODO/` (closed, or another repo) ends the walk. More than 10 hops, a cycle, or the target appearing in the expanded list is a hard stop (exit 4), not a silent truncation.
3. Reorders, writing `queue.md` only on success. `top`: the expanded list goes to the front, first-listed at #1 (queue `[X, Y, Z]`, `A B top` gives `[A, B, X, Y, Z]`; an unqueued id is added and promoted in one step). `before`: the list lands in order immediately above the target, so `T before Y` with `T` blocked by `K` yields `[..., K, T, Y, ...]`; everything else keeps its place. A repeated id keeps its first occurrence, so `A B top` where `A` is blocked by `B` yields `[B, A]`.

Exit: 0 ok (even if already in place, `CHANGED=0`), 1 unresolvable id or unqueued target, 2 usage, 4 cycle / over 10 hops / target in chain. Judgment stays here: whether `before` is the right place, and whether a pulled-up blocker is really wanted. The block shows the new head of the queue, or the neighborhood of the target, with `[blocker of T<id>, pulled up]` on pulled-up blockers.

**`bottom.sh`** moves the ids to the back in reverse order, so the first-listed id ends up last (queue `[X, Y, Z]`, `A B bottom` gives `[X, Y, Z, B, A]`). An unqueued id is added and demoted in one step. Exit: 0 ok, 1 unresolvable id, 2 usage. The block shows the new tail.

### 3. Commit, push, and merge — only if something changed

No place and exit 3 (all already queued): skip to step 4, nothing to land. No place otherwise: `BRANCH="docs/stage-$(date +%Y%m%d-%H%M%S)"; git checkout -b "$BRANCH"`.

```bash
bash <skills-root>/_gh/land.sh --branch "$BRANCH" --message "<message>" --title "<title>" --body "<body>" \
  -- dev/TODO/queue.md [dev/TODO/T<id>-*.md ...]
```

| Place | `--message` | `--title` | `--body` |
|---|---|---|---|
| none | `docs(queue): stage T<id> [T<id> ...]` | `docs(queue): stage T<id>` | `Queue staging.` |
| `top` | `docs(queue): move T<id> [T<id> ...] to the top` | `docs(queue): move T<id> to the top` | `Queue reorder.` |
| `before` | `docs(queue): move T<id> [T<id> ...] to immediately before T<targetId>` | `docs(queue): move T<id> before T<targetId>` | `Queue reorder.` |
| `bottom` | `docs(queue): move T<id> [T<id> ...] to the bottom` | `docs(queue): move T<id> to the bottom` | `Queue reorder.` |

- `land.sh` stages only the listed paths, commits, pushes and prints the PR URL. Pass every path of the script's `UNTRACKED=` line as an extra path, so a new task file (or a revived one, both its paths) lands with its queue row. Exit 3 = nothing to land (`git checkout "$ORIG_BRANCH"` and delete the empty `$BRANCH`); 4 = it refused, and 5 = the secret or name gate blocked the push: show its message.
- One invocation with several ids is ONE commit and ONE PR.
- **Scope discipline**: only `dev/TODO/queue.md` and, when newly untracked, the exact task files of the named ids. Every other working-tree change stays behind untouched.
- **No-network fallback**: if push or PR fails (offline, auth), report it, leave the working-tree change in place and say so explicitly.

Then drive the PR to merge with `/pr address <number>`. A queue change, with at most the task file it names, is lifecycle bookkeeping, not a code change: it auto-merges under the pure status-change carve-out in `dev/branch-merge-policy.md` once the standard gates pass. After the merge:

- No place: `bash <skills-root>/drive/scripts/post-merge.sh`, delete the local branch.
- Otherwise: `git checkout "$ORIG_BRANCH"` (`bash <skills-root>/drive/scripts/post-merge.sh` instead when that is `main`) and delete the local `$BRANCH`: back to the caller's actual branch, not a hardcoded `main`.

### 4. Echo confirmation

Show the script's confirmation block (`already at position N of M — no change`, `appended at position ...`, `inserted at position ..., immediately before T<blockedId> (it blocks T<blockedId>)`, or the new head, neighborhood or tail) and add `Landed: PR #<n> merged` (or `nothing to land — all already queued`).

## What this verb does NOT do

- **It touches only `queue.md`**: no `scheduled:` and nothing else in a task's frontmatter. `scheduled:` is stamped at IPM commit time (`/ccxp` Phase 2a); queue membership and iteration scheduling are separate.
- **No place never reorders** an already-queued task, even one ranked behind what it blocks: fix that with `before`, or let the next `/task sweep` catch it. It places only at first insertion, and looks only at direct blocking (`T` blocks `X` which blocks `Y`: it goes before `X`, not `Y`); transitive chains are `sweep`'s job, which re-checks every task on every run.
- **`top` follows `depends_on:` only**, the one field the lifecycle convention reserves for hard dependencies; pulling in every soft `related:` link would make it unpredictable.
- **A position, not a lock**: a task moved to the top can be passed by a later one. Move it again if it drifts, or raise it at the IPM.
- **`before` does not verify the blocking relationship is real**: it trusts the caller (a human, `/task queue` or `/task sweep`) and only repositions.
- **`bottom` does not park, close or reject**: the task stays open and workable.

## Cross-references

- `/task list`, `/task next` read `queue.md`; `/task sweep` enforces blocker ordering with `before`, keeps membership in sync with `dev/TODO/`, and catches what `queue` could not (transitive chains, blockers added after the fact).
