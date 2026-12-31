> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Post-merge branch hygiene, in two safety tiers. All logic is deterministic and
lives in `<skills-root>/cleanup-branch/scripts/cleanup-branch.sh` — this skill runs it and relays the
report; it does not re-derive the per-branch decisions.

## Argument

`$ARGUMENTS` selects the mode:

- `/pr cleanup` — PR-verified sweep of **all** local branches (§1)
- `/pr cleanup docs/foo` — PR-verified sweep scoped to one branch (§1)
- `/pr cleanup prune` — delete branches whose upstream is gone, no PR check (§2)
- `/pr cleanup prune --dry-run` — list what §2 would delete, don't delete (§2)
- `/pr cleanup worktrees [--apply]` — stale-worktree sweep (§3): a dry run unless `--apply`

## Workflow

```bash
bash <skills-root>/cleanup-branch/scripts/cleanup-branch.sh $ARGUMENTS
```

Relay its stdout as the report: a tab-separated `BRANCH / STATUS / PR` table
for §1; for §2 a `kept <branch>: <why>` line per branch that stays and a count.
Render the table as a table; keep every `kept` and `SKIPPED` line, it says what
is only on this machine and where. There is no per-branch judgment call left to make.

**Nothing that exists nowhere else is deleted** (`<skills-root>/_worktree/only-here.sh`,
the one check behind every cleanup path). A commit counts as existing elsewhere
when a remote ref reaches or names it (pull request heads included), its patch is
on the default branch, or a merged pull request of the branch holds it. A squash
or rebase merge is judged by what the pull request merged, not by today's default
branch. When that cannot be told (no network, `gh` failed), the branch stays.

- §1 needs a merged PR for the branch. A commit made after the merge keeps the
  branch: `SKIPPED: <n> commit(s) exist only here ... — needs human review`.
- §2 needs no merged PR, only that nothing is lost. It never touches the default
  branch or the one checked out; one held by another worktree is kept.
- An argument it does not know stops it (exit 2) before anything is done: a
  mistyped `--dry-run` deletes nothing.

## 3. Stale worktrees

`worktrees` runs `_repos/worktrees.sh sweep` (convention and rules: `_repos/README.md`, "Worktrees").

- Dry run by default: it lists what it would remove and changes nothing; `--apply` removes.
- Only merged, clean, idle worktrees of the job and legacy kinds go; anything dirty, unmerged, locked, in use by a live process or younger than 24 h is kept.
- Removal moves the directory to the Trash (`agent-pairing/scripts/trash.sh`), then drops the registration; the local branch is left for §1/§2.

## Important Notes

- The script exits non-zero only on a condition that needs a human call, never
  on a normal "nothing to clean up":
  - **`git checkout <default>` failed** (uncommitted changes on the current
    branch). Stop and report the error. Do **not** stash or discard to work
    around it — that's the caller's uncommitted work to decide on, not this
    skill's.
  - Any other non-zero exit (missing `origin` remote, `gh` auth failure,
    etc.) — report the stderr output verbatim and stop.
