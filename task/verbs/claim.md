> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Land the durable, cross-session `claimed_by` lock (`_session/task_claim.sh`) on a
task as its own PR to `main` — the same "claim PR" `/drive` Phase 1 opens before
any design or implementation work, extracted as a standalone step. Use this when
you want to claim a task and drive it yourself in the current conversation
(so the board and every other session see it as owned) without invoking the
full `/drive` implement→PR→merge loop.

## Argument

- `/task claim T<id>` (default) — release every task this clone currently holds,
  then claim `T<id>`. One claim PR carries both effects.
- `/task claim T<id> --force` — **manual-only takeover** of a task held by another
  claimant, live or not:
  - Only when the owner's words ask for it; never from `/drive`, `/autopilot`,
    `/pr address` or a script.
  - §1.3 runs `acquire T<id> --force`; commit message
    `docs(claim): claim T<id> (FORCED takeover from <previous>)`.
  - It records `claimed_takeover_from:`; the claim PR still merges normally (§1.5).
  - Not needed for a claim `reclaimable` calls stale (§1.2).
- Releasing a single claim is its own verb: `/task release T<id>` (`release.md`).
- `/task claim status` — read-only: report the claim(s) this clone currently holds.
  No PR.
- Why the claim lands as its own commit on its own `t<id>-claim` branch: the ccxp-hud
  band (`../../hud/scripts/hud-lib.sh`) reads the live working tree, so
  `branch: <name>` is `git symbolic-ref --short HEAD` and `TASK: <id>: <title>`
  is whichever `dev/TODO/*.md` has `claimed_by:` matching this clone's id.
  Staying on `main`, or collapsing acquire-then-release into one uncommitted
  moment, would show neither signal.

## Workflow

**Active repo (`/repo switch`).** `/task claim and /task release` acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `WORK=$(bash <skills-root>/_repos/active.sh work-root T<id> claim [--repo <path|name>])`: its own worktree of that repo (`_worktree/self-isolate.sh`), never its working tree; `.` means the cwd repo and nothing changes. **Wrong-repo guard (T20261217-350760):** with the cwd inside another git repo, `work-root` without `--repo` refuses (exit 7, nothing created, both repos named): pass the repo you mean (`--repo <path|name>`; a job in its own clone passes its clone), or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md). Release the worktree after landing.

**Self-isolation (claim and release only; `status` is read-only and never isolates).** Run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire T<id> claim)` and run everything from `$WORK` (absolute paths; never fall back to this clone); the worktree path is the claimant identity, so keep it and work there until `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"` after `/task release`; strip `--no-isolate` from the arguments first. `/drive` and `/task new` pass `--no-isolate`.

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
3. **Branch, release-others, acquire** (the only path: every repo, however many
   contributors, can have several agent sessions or clones at once, so the
   claim is always a PR):

   ```bash
   git checkout main && git pull
   git checkout -b t<id>-claim
   bash <skills-root>/_session/task_claim.sh release-others T<id>
   bash <skills-root>/_session/task_claim.sh acquire T<id>
   ```

   Bare `acquire` is **local-only**: the lock exists once the claim PR merges to
   `main`. After the merge, `bash <skills-root>/_session/task_claim.sh verify-landed T<id>`
   must print `landed` before any other work (branch on the stdout token).

   `release-others` frees every task this `cc1-<machine-id>:<path-hash>` identity
   currently holds except `T<id>` (release-on-pickup — keeps the claim count
   at ≤1 per clone); `acquire` sets `T<id>`'s `claimed_by` and flips
   `status: In Progress` (or `Design`, matching `/drive` Phase 1's own-judgment
   call on whether design work is still needed — default to `In Progress` if
   unsure).
4. **Commit and PR** — pure frontmatter change, docs-only, no other edits:

   ```bash
   git add dev/TODO/*.md dev/PARKING/*.md 2>/dev/null
   git commit -m "docs(claim): claim T<id>, release <other-ids-if-any>"
   git push -u origin t<id>-claim
   gh pr create --title "docs(claim): claim T<id>" --body "..."
   ```

   Hand off to `/pr address` — it auto-merges under the pure-status-change
   tier once CI is green.
5. **Conflict = you lost the race.** If the PR can't merge because another
   session's `claimed_by:` edit landed on `main` first (the merge conflicts
   on the same line), do not force it. `git checkout main && git pull`,
   re-read the task's new `claimed_by`, and report — the conflict **is** the
   lock rejecting the acquire. Don't re-attempt the same claim.
6. **Report:** which task got claimed, which (if any) got released, and the
   merged PR URL.

### §2. `/task claim status` — read-only

**Do not `grep` for `claimed_by:` across whole files** — a task's prose body
can mention `claimed_by:` in passing (e.g. citing another task's claim in a
history note), producing a false positive. Use `task_claim.sh read`, which
parses only the frontmatter fence, per candidate file:

```bash
ME=$(bash <skills-root>/_session/task_claim.sh claimant-id)
for f in dev/TODO/*.md dev/PARKING/*.md; do
  [ -f "$f" ] || continue
  id=$(basename "$f" | grep -oP '^T\d{8}-\d{6}')
  [ -n "$id" ] || continue
  out=$(bash <skills-root>/_session/task_claim.sh read "$id" 2>/dev/null)
  [ "$(printf '%s' "$out" | cut -f2)" = "$ME" ] && echo "$id: $out"
done
```

Report the matching task ID(s) and their current `status:`, or "no active
claims" if none. No branch, no PR — this never mutates anything.

## Important Notes

- **This skill only lands the lock — it does not implement, PR, or merge the
  task's actual work.** For the full pick→design→implement→PR→merge loop,
  use `/drive`. Reach for `/task claim` when you want the "somebody is working on
  this, and it's durable on `main`" guarantee without handing the rest of the
  session over to `/drive`'s task-selection and phase machinery — e.g. the
  user already told you which task to work on mid-conversation.
- **`≤1 active claim per clone` is the invariant `release-others` enforces.**
  Don't call `acquire` without a preceding `release-others` in the same PR —
  that's how claims silently accumulate on `main` until `/task next` finds
  nothing pickable for this clone (the failure mode `release-others` exists to
  prevent).
- **One repo = one set of task files.** `/task claim` operates on whichever repo's
  `dev/TODO/` the current working directory is in. For a cross-repo task
  (hub task file naming a `target-repo`), claim in the **hub** repo — the
  claim lock lives with the task file, not the implementation.
- Full verb/identity semantics: `_session/README.md` § "Task-claim lock".
