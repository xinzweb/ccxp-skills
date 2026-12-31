> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Move one or more tasks to the back of `dev/TODO/queue.md` — the explicit
"deprioritize this, work everything else first" override. Mirror image of
`/task top`: same mechanics, opposite extreme. Use it for tasks that turned out
less important than their current position implies (a `ccxp` auto-file that
landed too high, a nice-to-have that shouldn't compete with real work).

## Argument

One or more `T<id>`s, space-separated. `/task bottom T<id1> T<id2> T<id3>` moves
`T<id1>` to the very last position, `T<id2>` to second-to-last,
`T<id3>` to third-to-last, pulling everything else up —
**first-listed wins the very bottom.** (Same "first argument wins the
extreme slot" contract as `/task top`, just the opposite slot.)

**Active repo (`/repo switch`).** The queue changed is the one of the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). Bare `bottom.sh --dry-run` previews its `origin/<default>`. A real run in the cwd repo is unchanged. When the session acts on another repo (the cwd is outside any git repo, or `--repo <path|name>` names it), `bottom.sh` opens its own worktree of that repo (`active-work-root`: `_worktree/self-isolate.sh`, branch `t<id>-queue-bottom-<timestamp>` off a freshly fetched `origin/<default>`, one worktree per run), edits `queue.md` there and prints the path: commit and land it from there (`/pr land`), then release the worktree. It never edits the other clone's working tree and never needs a `cd` or a checkout. `--repo` takes a path or a registry name; the cwd repo, a repo without origin and a path that already is a linked worktree are used as given. **Wrong-repo guard (T20261217-350760).** With the cwd inside another git repo and no `--repo`, a real run is refused (exit 7, nothing created; the message names both repos): pass `--repo <path|name>` or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md).

## Behavior

### 1. Resolve each task

Same resolution and hard-stop rules as `/task stage` step 1 — glob
`dev/TODO/T<id>-*.md`, delegate zero-match diagnosis to
`bash <skills-root>/_taskid/in-this-repo.sh "T<id>"`, hard-fail on any ID
that doesn't resolve to a file in this repo's `dev/TODO/`. Do not partially
apply — resolve every ID before touching `queue.md`.

### 2. Branch off `origin/main`, then reorder `queue.md`

Not whatever is checked out: a feature branch's commits must never ride along in a queue PR (as `/task top` step 1).

```bash
ORIG_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git fetch origin main -q
BRANCH="docs/bottom-$(date +%Y%m%d-%H%M%S)"
git checkout -b "$BRANCH" origin/main  # fails on conflicting local changes: commit first, retry
```

```bash
bash <skills-root>/task/scripts/bottom.sh [--dry-run] T<id> [T<id> ...]
```

`bottom.sh` is `<skills-root>/_queue/queue-op.sh bottom` (unit-tested in `tests/queue_op.bats`).

- Resolves every id to a single `dev/TODO/T<id>-*.md` before touching `queue.md` (exit 1 on any miss, nothing written).
- Moves the ids to the back through `_queue/queue.sh` in reverse order, so the first-listed id ends up last. An unqueued id is added and demoted in one step. Queue `[X, Y, Z]`, `/task bottom A B` gives `[X, Y, Z, B, A]`.
- Stdout: the confirmation block (new tail), then `CHANGED=0|1` and `UNTRACKED=<paths>`. Exit: 0 ok, 1 unresolvable id, 2 usage.

### 3. Commit, push, and merge

```bash
bash <skills-root>/_gh/land.sh --branch "$BRANCH" --message "docs(queue): move T<id> [T<id> ...] to the bottom" \
  --title "docs(queue): move T<id> to the bottom" --body "Queue reorder." -- dev/TODO/queue.md
```

`land.sh` stages only the listed paths, commits, pushes and prints the PR URL. Exit 3 = nothing to land (`git checkout "$ORIG_BRANCH"` and delete the empty `$BRANCH`); exit 4 = it refused, and 5 = the secret or name gate blocked the push: show its message.

Then drive the PR to merge with `/pr address <number>`. Pure `queue.md`
reorder — lifecycle bookkeeping, not a code change — auto-merges under the
pure status-change carve-out in `dev/branch-merge-policy.md` once standard
gates pass. After merge: `git checkout "$ORIG_BRANCH"` (`bash <skills-root>/drive/scripts/post-merge.sh`
instead if that is `main`), delete the local `$BRANCH`.

### 4. Echo confirmation

Show the script's tail block and add `Landed: PR #<n> merged`.

## What this skill does NOT do

- **Does not write `scheduled:`** or anything else in the task's own frontmatter — it only touches `queue.md`.
- **Does not park or close the task.** A `/task bottom`'d task is still open and workable, just deprioritized — if it should stop being actively tracked at all, that's `/task sweep`'s park/close flow, not this.
- **Is not a rejection of the task's validity.** Use it for "this can wait," not as a substitute for actually deciding a task is wrong/obsolete (park or close it instead).

## When NOT to use `/task bottom`

- **The task should be closed or parked**, not just deprioritized — see `/task sweep`.
- **You just want to see what's last** — read `dev/TODO/queue.md`'s tail directly; no need to reorder anything.

## Cross-references

- `/task top` — the mirror-image front-of-queue mover; same mechanics, opposite end
- `/task stage` — append-if-missing at the bottom, but does NOT demote an already-queued task (that's this skill's job)
- `/task list`, `/task next`, `/task sweep` — `list`/`next` read `queue.md`; `sweep` keeps its membership in sync with `dev/TODO/`
