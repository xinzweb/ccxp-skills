# `/task claim` — hold a task, drop it, or show what is held

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Land the durable, cross-session `claimed_by` lock (`_session/task_claim.sh`) on a
task as its own PR to `main` — the same "claim PR" `/drive` Phase 1 opens before
any design or implementation work, extracted as a standalone step. Use this when
you want to claim a task and drive it yourself in the current conversation
(so the board and every other session see it as owned) without invoking the
full `/drive` implement→PR→merge loop.

## Argument

- `/task claim T<id> [--no-isolate] [--repo <path|name>]` (default) — release the task this clone's claim desk holds,
  then claim `T<id>`. One claim PR carries both effects.
- `/task claim T<id> --force` — **manual-only takeover** of a task held by another
  claimant, live or not:
  - Only when the owner's words ask for it; never from `/drive`, `/autopilot`,
    `/pr address` or a script.
  - §1.3 runs `acquire T<id> --force`; commit message
    `docs(claim): claim T<id> (FORCED takeover from <previous>)`.
  - It records `claimed_takeover_from:`; the claim PR still merges normally (§1.5).
  - Not needed for a claim `reclaimable` calls stale (§1.2).
- `/task claim release T<id> [<final-status>] [--no-isolate] [--repo <path|name>]` — drop one claim
  without acquiring another (§3). `<final-status>` defaults to `Open`.
- `/task claim status` — read-only: report the claim(s) any working tree of this clone holds.
  No PR.
- Any other word (such as `T<id> release`; the flags above are not one) is a usage error: show this
  list and stop. Never claim or release on a guess.
- Why the claim lands as its own commit on its own `t<id>-claim` branch: the ccxp-hud
  band (`../../hud/scripts/hud-lib.sh`) reads the live working tree, so
  `branch: <name>` is `git symbolic-ref --short HEAD` and `TASK: <id>: <title>`
  is whichever `dev/TODO/*.md` has `claimed_by:` matching this clone's id.
  Staying on `main`, or collapsing acquire-then-release into one uncommitted
  moment, would show neither signal.

## Workflow

**Active repo (`/repo switch`).** `/task claim` (and `claim release`) acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `ENTRY=$(bash <skills-root>/_repos/active.sh work-root T<id> entry [--repo <path|name>])`; `.` means the cwd repo and nothing changes. A path is a worktree of that repo (`_worktree/self-isolate.sh`), only the way into it, never the place to work: a claim or release branch could not be made while it held that name. Take that repo's claim desk from inside it, `WORK=$(cd "$ENTRY" && bash <skills-root>/_session/task_claim.sh desk)`, then, only when `$ENTRY` ends in `-entry` (a tree you passed with `--repo` is not yours to remove), `bash <skills-root>/_worktree/self-isolate.sh release "$ENTRY"`; self-isolation below is then done. Any other tree this needs (the `seat-held:` fallback below) is acquired from inside `$ENTRY`, before releasing it, so it is that repo's. Never its working tree. **Wrong-repo guard (T20261217-350760):** with the cwd inside another git repo, `work-root` without `--repo` refuses (exit 7, nothing created, both repos named): pass the repo you mean (`--repo <path|name>`; a job in its own clone passes its clone), or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md). Release the worktree after landing.

**Self-isolation (claim and claim release only; `status` is read-only and never isolates).** Run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_session/task_claim.sh desk)` and run everything from `$WORK` (absolute paths; never fall back to this clone). The claim desk is one worktree per clone, made with `_worktree/self-isolate.sh acquire claim desk` and started at `origin/<default>` on every run; the path is the claimant identity (T20261230-160769), so the next `/task claim` frees the claim taken before it and `/task claim release` frees it from there. `seat-held:` (exit 4) means another live session of this clone is using the desk: use `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire T<id> claim)` for this claim, which is then its own and is not freed by a later desk claim. Keep the tree and work there until `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"` after `/task claim release` (once its release PR has merged); strip `--no-isolate` from the arguments first. A claim made in another working tree (a `/drive` task worktree, this clone) belongs to that tree and is left alone; `status` lists them all. `/drive` and `/task new` pass `--no-isolate`.

### §1. `/task claim T<id>` — claim, releasing everything else this clone holds

1. **Clone-locality guard.** `bash <skills-root>/_taskid/in-this-repo.sh T<id>`
   — exit 0 = the task file lives in this repo's `dev/TODO`/`dev/PARKING`;
   non-zero = wrong clone (it names the sibling clone that has it). Don't
   proceed past a non-zero result — `cd` there instead.
2. **Free + claimable checks.**
   - `bash <skills-root>/_session/task_claim.sh read T<id>` — if
     `claimed_by` is set and is **not** this session's own id
     (`task_claim.sh claimant-id`), the task is held by another agent. Check
     `task_claim.sh reclaimable T<id>` — `live` means stop and report who
     holds it; `reclaimable` means a stale claim that plain `acquire` takes
     over, by this same judgment, without `--force`: it prints
     `taken-over:<previous>` and records `claimed_takeover_from:` (a
     removed clone or a dead or rebooted same-host agent (clone lock) at once
     unless the task is in Review or a PR is active, an ended session after an hour, otherwise 12
     hours without activity; your own claim and takeover PRs do not count).
   - `bash <skills-root>/_session/lint_frozen.sh is-frozen dev/TODO/T<id>-*.md`
     — exit 0 (frozen) means the claim PR cannot merge (a pre-existing
     frontmatter lint failure the changed-mode check will re-trip). Report
     the freeze reason and stop rather than opening an un-mergeable PR.
3. **Branch, release-others, acquire, commit** (the only path: every repo, however many
   contributors, can have several agent sessions or clones at once, so the
   claim is always a PR). From the desk (or the isolated tree you already are in), on a
   fresh branch off the default branch — never `git checkout main`, which a linked
   worktree cannot do while the clone has it checked out:

   ```bash
   git fetch -q origin && git checkout -q -B t<id>-claim origin/main
   bash <skills-root>/drive/scripts/claim-pr.sh T<id> --message "docs(claim): claim T<id>"
   ```

   With `--force`, run `bash <skills-root>/_session/task_claim.sh acquire T<id> --force`
   between the two lines.

   `claim-pr.sh` runs `release-others` (every task this working tree's
   `cc1-<machine-id>:<path-hash>` identity holds except `T<id>`) and `acquire`
   (`claimed_by`, `status: In Progress`), and commits only the task files it
   changed; a `Design` task keeps `Design` (`--status Design` sets it). When it
   takes over a stale claim it prints `reclaimed:T<id> from=<holder>`, commits
   that one file (the PR gate admits no other shape) and names the claims it
   kept as `still-held:T<other>`: release each with `/task claim release` after the
   claim PR merges. The claim is **local-only** until that PR is on `main`:
   then `bash <skills-root>/_session/task_claim.sh verify-landed T<id>` must
   print `landed` before any other work (branch on the stdout token).
4. **Push and PR** — the commit is a pure frontmatter change:

   ```bash
   bash <skills-root>/gcpr/scripts/gcpr-prep.sh prepush --base main &&
   git push -u origin t<id>-claim &&
   gh pr create --title "docs(claim): claim T<id>" --body "..."
   ```

   Hand off to `/pr address`: it merges once CI is green, and starts no review
   agent when the diff is only this claim or release (its §2.d, `proven`).
5. **Conflict = you lost the race.** If the PR can't merge because another
   session's `claimed_by:` edit landed on `main` first (the merge conflicts
   on the same line), do not force it. `git fetch origin && git checkout --detach origin/main`,
   re-read the task's new `claimed_by`, and report — the conflict **is** the
   lock rejecting the acquire. Don't re-attempt the same claim.
6. **Report:** which task got claimed, which (if any) got released, and the
   merged PR URL.

### §2. `/task claim status` — read-only

```bash
bash <skills-root>/_session/task_claim.sh held   # <id> <status> <working tree> per claim; nothing = none
```

It reads the claims on `origin/main` and matches them against every working tree of
this clone and its claim desk. **Do not `grep` for `claimed_by:` across whole
files** — a task's body can mention it in passing. No branch, no PR — this never
mutates anything.

### §3. `/task claim release T<id>` — release one claim without acquiring another

Drop the lock on one task (abandoning it, or handing it back) as its own
claim-style PR. Same machinery as §1: follow §1 steps 1-6 for the guards and the
PR, branch and merge plumbing, with one change. Replace §1.3 and its commit with:

```bash
git fetch -q origin && git checkout -q -B t<id>-release origin/main &&   # a failed checkout stops here
bash <skills-root>/_session/task_claim.sh release T<id> Open --mine &&
f=$(ls dev/TODO/T<id>-*.md dev/PARKING/T<id>-*.md 2>/dev/null | head -1) &&
git commit -m "docs(claim): release T<id>" -- "$f" &&   # that one file, never a glob of the task folders
bash <skills-root>/gcpr/scripts/gcpr-prep.sh prepush --base main &&
git push -u origin t<id>-release && gh pr create --title "docs(claim): release T<id>" --body "..."
```

- Exit 3: somebody else holds the claim. Say who, and stop. Only when the owner then says to release it anyway, run the block again without `--mine`.
- `<final-status>` goes where the block says `Open`: pass another one (for example `Review`) when that is why the claim is dropped, matching `/drive` Phase 7's close-release convention.
- The clone-locality guard and the `/pr address` hand-off are §1.1 and §1.4 unchanged; there is no race to lose, so §1.5 does not apply.

## Important Notes

- **This skill only lands the lock — it does not implement, PR, or merge the
  task's actual work.** For the full pick→design→implement→PR→merge loop,
  use `/drive`. Reach for `/task claim` when you want the "somebody is working on
  this, and it's durable on `main`" guarantee without handing the rest of the
  session over to `/drive`'s task-selection and phase machinery — e.g. the
  user already told you which task to work on mid-conversation.
- **`≤1 active claim per working tree` is the invariant `release-others` enforces.**
  Don't call `acquire` without a preceding `release-others` in the same PR —
  that's how claims silently accumulate on `main` until `/task next` finds
  nothing pickable for this clone (the failure mode `release-others` exists to
  prevent).
- **One repo = one set of task files.** `/task claim` operates on whichever repo's
  `dev/TODO/` the current working directory is in. For a cross-repo task
  (hub task file naming a `target-repo`), claim in the **hub** repo — the
  claim lock lives with the task file, not the implementation.
- Full verb/identity semantics: `_session/README.md` § "Task-claim lock".
