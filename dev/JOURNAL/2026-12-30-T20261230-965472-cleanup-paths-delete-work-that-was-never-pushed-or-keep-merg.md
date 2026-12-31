---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Cleanup paths delete work that was never pushed, or keep merged branches"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-965472: Cleanup paths delete work that was never pushed, or keep merged branches

## Problem

- Branch, worktree and clone cleanup decides by 'remote gone' or a whole-tree comparison, never by whether the branch holds commits that exist nowhere else.
- `ccxp/scripts/sync-and-prune-branches.sh:133` (severe): Phase 0 force-deletes (git branch -D) every local branch whose remote branch is gone, even when it holds commits that were never pushed. For the branch it is leaving it first prints 'The branch stays local; push and open a PR or the work is stranded' and then deletes that same branch, so the commits are reachable from no ref.
  - Proof: Ran sync-and-prune in a fixture: warned 'branch stays local' then 'Deleted branch t1-feature'; unpushed commit left only in reflog
- `cleanup-branch/scripts/cleanup-branch.sh:51` (medium): /pr cleanup prune force-deletes a branch whose remote is gone even when it holds commits that were never pushed, with no warning; the dry run does not mention them either.
  - Proof: Same fixture: dry run lists only the name, prune deletes it and the commit leaves git log --all; cleanup.md does document that prune always force-deletes
- `cleanup-branch/scripts/cleanup-branch.sh:41` (medium): `/pr cleanup prune` treats any second argument other than the exact string --dry-run (for example -n or --dryrun) as a real run and force-deletes every gone-upstream branch, including commits that were never pushed. A mistyped preview deletes instead of previewing; the argument is not validated.
  - Proof: Fixture: 'cleanup-branch.sh prune -n' force-deleted feat-x with an unpushed commit, rc=0
- `cleanup-branch/scripts/cleanup-branch.sh:51` (medium): /pr cleanup prune stops half way when one gone branch is checked out in another worktree (common with job worktrees): the remaining branches are not deleted and no count is reported.
  - Proof: Fixture: prune stopped at a-held (worktree) with rc=1, b-free still listed, no count
- `cleanup-branch/scripts/cleanup-branch.sh:51` (medium): `prune` stops at the first gone-upstream branch that is checked out in a linked worktree: the delete fails, set -e ends the script, the remaining stale branches are left and no summary is printed. Branches held by worktrees are common where jobs work in worktrees.
  - Proof: Same run as `cleanup-branch/scripts/cleanup-branch.sh:51`
- `cleanup-branch/scripts/cleanup-branch.sh:92` (medium): /pr cleanup keeps a squash- or rebase-merged branch, saying it needs human review, as soon as anything else has been merged to main since. It compares the whole tree of the branch with today's main, not with what the PR merged, although cleanup.md says such branches are handled.
  - Proof: Fixture: squash merge plus one later commit on main, gh stubbed merged: SKIPPED diverges, branch kept
- `cleanup-branch/scripts/cleanup-branch.sh:92` (medium): The PR-verified sweep compares the branch tree with the current main tree. After a squash or rebase merge, as soon as any other commit lands on main the trees differ, so a fully shipped branch is reported 'diverges from main since PR merge - needs human review' and is not cleaned up. This is the normal case the sweep exists for, and the user is told the branch may carry extra work when it does not.
  - Proof: Same run as `cleanup-branch/scripts/cleanup-branch.sh:92`
- `cleanup-branch/scripts/cleanup-branch.sh:83` (medium): When gh cannot answer (not logged in, network), /pr cleanup reports every branch as 'skipped: no merged PR' and exits 0, so the user believes none was merged. cleanup.md says a gh auth failure stops with its error.
  - Proof: GH_SCRIPT stub exiting 4 'not logged in': 'feat skipped: no merged PR', rc=0; cleanup.md says gh auth failure stops with its error
- `cleanup-branch/scripts/cleanup-branch.sh:83` (medium): When gh fails (not logged in, wrong account, network), the sweep reports every branch as 'skipped: no merged PR' and exits 0. The user believes no PR was merged. The verb file says a gh auth failure gives a non-zero exit whose stderr is to be reported, which cannot happen.
  - Proof: Same run as `cleanup-branch/scripts/cleanup-branch.sh:83`
- `cleanup-branch/scripts/cleanup-branch.sh:62` (medium): The PR-verified sweep hard-codes `main`. In a repository whose default branch is master (or another name) it cannot run at all, and the error blames uncommitted changes. `prune` in the same script detects the default branch.
  - Proof: Fixture with default branch master: pathspec 'main' error then 'likely uncommitted changes', rc=1
- `autopilot/SKILL.md:62` (medium): Unpushed work of a cycle can be destroyed: off gives the running agent 2 minutes to push, stops it, then removes its clone with rm -rf without looking for uncommitted or unpushed changes; Phase 3 likewise removes a dirty leftover clone.
  - Proof: autopilot/SKILL.md:61-62 and 86 remove clones with rm -rf after TaskStop or when dirty; grep of autopilot/ finds no status or unpushed-commit check.
- `_worktree/self-isolate.sh:100` (medium): release force-removes the worktree without checking for unpushed work. Uncommitted changes are deleted after a one-line note, and commits on a detached HEAD become unreachable with no message at all. /pr address works on a detached HEAD and says to release on exit, including early exits (failed push, safety valve).
  - Proof: acquire, detach, commit, untracked file, release: only 'discarding uncommitted changes', rc=0, no ref contains the commit; pr/verbs/address.md:117 says release on exit

## Wanted

- No cleanup path (/pr cleanup, /ccxp Phase 0, autopilot off, self-isolate release) removes a commit or file that is on no remote; an unknown argument or a failed gh call stops it instead of acting.

## Test that is red today

- BATS: a branch with one unpushed commit and a deleted remote branch survives sync-and-prune-branches.sh and cleanup-branch.sh prune.

## Closed (2026-12-30)

Shipped in [PR #952](https://github.com/xinzweb/ccxp-skills/pull/952).

- Every finding was reproduced by a red test in `tests/cleanup_keeps_work.bats` (real local bare repositories), then mended at one place: `_worktree/only-here.sh` answers "does this hold a commit or file that exists nowhere else?" for all four cleanup paths.
- The two findings about one worktree-held branch, the two about today's `main` and the two about a failed `gh` call are each one fault reported twice.
- Changed against 10.14.0: `release` keeps a worktree with uncommitted files; `/autopilot off` moves a clone to the Trash, or keeps it; `prune` keeps a gone branch whose commits are nowhere else.
- Left: a submodule path with a space keeps its clone after a pull (safe side). `/drive` Phase 7 still removes its own `/tmp` clones without this check; that text is outside this task's findings.
- Not proven here: no live `/autopilot off` run.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, red tests first (followed as written, not loaded through the Skill tool)
- Verification (`/check done`): suites run and read before the PR; not loaded through the Skill tool
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, the independent review's findings were all right and mended
