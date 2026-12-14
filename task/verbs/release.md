# `/task release` — release one claim without acquiring another

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Drop the durable `claimed_by` lock on one task (abandoning it, or handing it back) as its own claim-style PR, without acquiring another. Same machinery as `claim.md` in this directory; read that file's §1 steps 1-6 and its "Solo-repo mode" section for the guards and the PR/branch/merge plumbing, and follow them with the one change below.

## Argument

`T<id> [--no-isolate] [<final-status>]`; `<final-status>` defaults to `Open`.

## Workflow

**Active repo (`/repo switch`).** `/task release` acts on the repo this session acts on (`active-resolve`: the session record, never another session's pointer file). When that is not the cwd repo, work from `WORK=$(bash <skills-root>/_repos/active.sh work-root T<id> release)`: its own worktree of that repo (`_worktree/self-isolate.sh`), never its working tree; `.` means the cwd repo and nothing changes. Release the worktree after landing.

**Self-isolation.** Same rule as `claim.md` ("Self-isolation"): run `bash <skills-root>/_worktree/self-isolate.sh isolated [--no-isolate]`; on exit 1, `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire T<id> claim)` and run everything from `$WORK` by absolute path; after the release PR merges, `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"`. Strip `--no-isolate` first.

Replace `claim.md` §1.3's `release-others` and `acquire` with only:

```bash
bash <skills-root>/_session/task_claim.sh release T<id> Open
```

- Pass a different final status (for example `Blocked by T...`) when that is why the claim is dropped, matching `/drive` Phase 7's close-release convention.
- The clone-locality guard, the commit, the push, the PR and the `/address-pr` hand-off are `claim.md` §1.1, §1.4 and §1.6 unchanged; there is no race to lose, so §1.5 does not apply.
