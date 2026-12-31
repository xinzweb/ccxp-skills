---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Skill steps leave their changes uncommitted or in the user's clone"
---

# T20261231-208674: Skill steps leave their changes uncommitted or in the user's clone

## Problem

- Steps write task, queue, report or knowledge files with no commit, push or pull request step, often in the checkout the user is working in.
- `drive/SKILL.md:73` (medium; new): Auto-pick runs /task sweep and flips the task status in the user's own clone, and only afterwards moves to an isolated worktree. The sweep never commits, so queue changes, auto-closed task moves and the status edit stay as uncommitted changes in the user's clone and never reach the default branch. This contradicts 'Writes never happen in the ambient clone'; line 119 even calls that sweep read-only.
  - Checked: Read the order: sweep and status flip come before the self-isolation paragraph; neither the sweep verb nor its script has a commit step for the sweep and auto-close changes.
- `task/verbs/sweep.md:9` (medium; new): In the current repo /task sweep edits queue.md and moves task files in whatever checkout and branch the user has, although the file says sweep works in a worktree. No step commits, pushes or opens a PR for the queue sync, dropped dependencies or auto-closed tasks. The changes stay staged in the user's clone, where a later unrelated commit picks them up, and they never reach the default branch from which /drive's auto-pick then makes its worktree.
  - Checked: Read the sweep verb and the drive auto-pick order, then ran the apply phases in a scratch repo: the queue edit and the journal move stayed uncommitted on main. No step commits or lands them except the one for approved parking.
- `retro/SKILL.md:458` (medium; still open since 2026-12-30, line as of f95e4da8): No step commits, pushes or opens a PR for the retro report, the action-item tasks, velocity.json or the chore updates. Other steps refer to 'this retro's own PR', but Phase 5 only says to create the file, so an unattended run in a worktree ends with everything uncommitted (or, after the journal sweep, uncommitted on the sweep branch) and the next retro cannot find the prior report.
  - Checked: Read retro/SKILL.md: only the journal sweep has commit, push and PR commands. Phase 5 only creates the report, while chore, velocity and ccxp text refer to the retro's own PR that no step opens.
- `rca/SKILL.md:173` (medium; still open since 2026-12-30, line as of f95e4da8): The knowledge-base entry in dev/known-failures.md is never committed. A job running in an isolated worktree loses it, so later runs never match it and the 'open task already exists' check never fires.
  - Checked: Read rca step 7 and grepped its callers: dev/known-failures.md is written after the task landing and no step commits it.
- `rca/SKILL.md:150` (medium; still open since 2026-12-30, line as of f95e4da8): The scheduled: stamp is applied after /task top has already committed, merged and left its branch, so it is never committed. On a caller branch other than main the task file is not even in the working tree, and the task stays mapped to no iteration.
  - Checked: Read rca step 6 and task/verbs/top.md: the stamp comes after /task top has merged and switched back, with no later commit; stamp-scheduled.sh on an absent file exits 0 silently.
- `drive/scripts/post-merge.sh:24` (medium; new): Run from the task's linked worktree while the user's own clone is on a feature branch, the script switches the worktree onto the default branch. The user's clone can then no longer check out that branch ('already used by worktree'). A parked or blocked task keeps its worktree, so the branch can stay taken for a long time.
  - Checked: Made-up repository: the script printed 'on main' in the linked worktree, then checking out main in the clone failed with 'already used by worktree'.
- `task/verbs/new.md:114` (low; still open since 2026-12-30, line as of f95e4da8): The epic member line added by '/task new' never gets committed: new.md says to stage the epic file in step 5's commit, but step 5 hands over to '/task stage', which commits only queue.md and the new task files (and in its own worktree does not even have the epic edit). Checked 2026-12-31: partly mended. The missing edit in the worktree is mended; the epic file still stays uncommitted.
- `task/verbs/top.md:36` (low; new): When /task top or bottom targets another repo (--repo), the numbered step 1 still creates and switches to a new docs branch in the current repo, which the queue change never uses and which nothing switches back from unless a merge follows there. This contradicts the same file's promise that no checkout is needed. With the working directory outside any git repo the step's commands just fail.
- `task/verbs/stage.md:45` (low; new): /task stage (also run by /task new) edits queue.md on whatever branch is checked out and only then branches from that HEAD, unlike top and bottom. From a feature branch with its own commits, when the queue has moved on origin/main, the mended land.sh refuses with exit 4; stage.md gives no step for that, and the edited queue.md is left uncommitted on a stray docs/stage-* branch.
- `epic/scripts/epic.sh:285` (low; still open since 2026-12-30, line as of f95e4da8): /epic refresh E<n> rewrites links in every epic file but reports only the requested one, so other epic files are left modified without the user knowing.
- `journal-compact/SKILL.md:28` (low; still open since 2026-12-30, line as of f95e4da8): The commit step never says to create a branch first, so following it from the default branch commits there before the PR; `git add dev/JOURNAL/` also stages any unrelated uncommitted journal files.

## Wanted

- Every file a skill writes is written in its own worktree and landed by a named step; the user's clone keeps its branch and stays clean.

## Test that is red today

- BATS: after `task sweep` and after `post-merge.sh` the fixture's user clone has the same branch and a clean status.
