# `/task release` — release one claim without acquiring another

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Drop the durable `claimed_by` lock on one task (abandoning it, or handing it back) as its own claim-style PR, without acquiring another. Same machinery as `claim.md` in this directory; read that file's §1 steps 1-6 for the guards and the PR/branch/merge plumbing, and follow them with the one change below.

## Argument

`T<id> [--no-isolate] [<final-status>]`; `<final-status>` defaults to `Open`.

## Workflow

**Active repo (`/repo switch`).** `/task release` acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `WORK=$(bash <skills-root>/_repos/active.sh work-root T<id> release [--repo <path|name>])`: its own worktree of that repo (`_worktree/self-isolate.sh`), never its working tree; `.` means the cwd repo and nothing changes. **Wrong-repo guard (T20261217-350760):** with the cwd inside another git repo, `work-root` without `--repo` refuses (exit 7, nothing created, both repos named): pass the repo you mean (`--repo <path|name>`; a job in its own clone passes its clone), or set `CCXP_NO_ACTIVE=1` (`DRIVE_NO_ACTIVE=1` works too) to ignore the session's repo. The rule, once: [`_repos/README.md`](../../_repos/README.md). Release the worktree after landing.

**Self-isolation.** Same rule as `claim.md` ("Self-isolation"): run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_session/task_claim.sh desk)` (the worktree made by `_worktree/self-isolate.sh acquire claim desk`) and run everything from `$WORK` by absolute path; after the release PR merges, `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. Strip `--no-isolate` first.

Replace `claim.md` §1.3 and the commit with:

```bash
git fetch -q origin && git checkout -q -B t<id>-release origin/main
bash <skills-root>/_session/task_claim.sh release T<id> Open
f=$(ls dev/TODO/T<id>-*.md dev/PARKING/T<id>-*.md 2>/dev/null)
git commit -m "docs(claim): release T<id>" -- "$f"   # that one file, never a glob of the task folders
git push -u origin t<id>-release && gh pr create --title "docs(claim): release T<id>" --body "..."
```

- Pass a different final status (for example `Review`) when that is why the claim is dropped, matching `/drive` Phase 7's close-release convention.
- The clone-locality guard and the `/pr address` hand-off are `claim.md` §1.1 and §1.4 unchanged; there is no race to lose, so §1.5 does not apply.
