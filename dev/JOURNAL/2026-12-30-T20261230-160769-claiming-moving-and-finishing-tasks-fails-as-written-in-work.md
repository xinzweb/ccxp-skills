---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Claiming, moving and finishing tasks fails as written in worktrees and on takeover"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-160769: Claiming, moving and finishing tasks fails as written in worktrees and on takeover

## Problem

- The /task, /drive and ritual steps still assume one checkout, and the claim gate and lifecycle text did not follow the new automatic takeover.
- `task/verbs/claim.md:12` (medium): Self-isolation gives every claim its own worktree, and the worktree path is the claimant identity. So '/task claim' does not release the task claimed before it (the promised 'release every task this clone holds' and the one-claim-per-clone rule silently fail), and '/task claim status', which never isolates, reports no active claims from the main clone.
  - Proof: Scratch repo, two claims in the self-isolation worktrees: release-others printed nothing, main held two claims with different ids, main clone's claimant-id a third.
- `task/verbs/claim.md:64` (medium): Claim and release run inside a worktree that is already on branch t<id>-claim, yet step 1.3 starts with 'git checkout main && git pull' and 'git checkout -b t<id>-claim'. When the main clone is on a feature branch, the checkout moves the worktree to main, the branch creation fails, the claim is committed on local main, and the pushed claim branch is empty, so no claim PR can be opened.
  - Proof: Scratch repo, main clone on feature/x: worktree switched to main, checkout -b failed, claim committed on local main, pushed claim branch 0 commits ahead.
- `task/verbs/claim.md:83` (medium): In a repo with no file in dev/PARKING the claim commit cannot be made: git rejects the unmatched pathspec and stages nothing at all, and '2>/dev/null' hides the reason. release.md uses the same step. The dev/TODO/*.md glob also stages unrelated untracked task files into a PR described as a pure status change.
  - Proof: Scratch repo without dev/PARKING: the verb's git add rc 128, nothing staged, commit rc 1.
- `task/verbs/new.md:139` (medium): '/task new --repo <other repo>' cannot finish. The task file is written in the '-new' worktree, but step 5 says to run '/task stage T<id> --repo' with the same value, which looks for the file in the other repo's main clone and fails with 'does not resolve'.
  - Proof: Scratch repos: work-root --repo gave a -new worktree, file written there; stage.sh --repo (path and registry name, from both folders) failed 'does not resolve'.
- `task/verbs/new.md:139` (medium): new.md tells '/task new' to run a plain '/task stage', while stage.md says '/task new' passes --no-isolate. Following new.md, stage isolates and commits a copy of the new task file; the untracked original stays in the main clone and the next 'git pull' there aborts.
  - Proof: new.md:139 has no --no-isolate, stage.md:23 says /task new passes it; isolated path run in scratch: git pull aborted on the untracked copy although identical.
- `task/verbs/sweep.md:63` (medium): Reviving a parked task as written puts a queue row on main without its file: the new text asks for the git mv and the queue row in one commit via '/task stage', but stage commits only queue.md (the staged rename is not 'untracked'), leaving the move uncommitted. In stage's own worktree the revived file does not exist at all.
  - Proof: Scratch: git mv from PARKING, stage.sh gave UNTRACKED= empty, land.sh committed only queue.md, rename left staged; in a stage worktree the id does not resolve.
- `_session/task_claim.sh:908` (medium): Plain acquire now takes over a stale claim, so the claim script can build a takeover claim PR that the PR gate cannot merge. The script also runs release-others and commits both task files; the gate admits a takeover only when the PR changes exactly one file, so it answers 'owned by another session' (exit 21) and the drive run cannot get past its claim PR. The same refusal applies when the Design status is passed for a task whose status on main was In Progress. Before the change the script stopped at the refused acquire.
  - Proof: claim-pr.sh with stale foreign claim on T1 and own claim on T2 committed 2 files; claim-takeover.sh requires changedFiles=1 and entry-gate.sh then exits 21
- `lifecycle.md:93` (medium): lifecycle.md says another claimant's claim can be taken only by hand with --force and the owner's words. A plain `acquire` now takes over a reclaimable claim, so an agent or user relying on lifecycle.md believes a claim is safer than it is.
  - Proof: `lifecycle.md:93` says takeover only by `--force`; the `task_claim.sh` header and `_session/README.md:120` say plain acquire takes a reclaimable claim.
- `drive/SKILL.md:145` (medium): Isolation is on by default, so /drive runs the task from a linked worktree. Every post-merge step there says `git checkout main && git pull && git remote prune origin` (claim PR, design PR, blocker pop-back, Phase 7), and git refuses that while the primary clone has main checked out. Release of a claim 'from a fresh main' cannot be done as written either, and local main stays stale for the scripts that default to it (classify-change.sh, verify-close.sh).
  - Proof: Fixture: self-isolate.sh acquire then 'git checkout main' in the worktree: fatal, 'main' is already used by worktree, rc=128
- `_threads/threads.sh:40` (medium): Ritual jobs run in a linked worktree (CCXP_CRON_MODE=1), but the escalation state file is a cwd-relative ignored file that a new worktree does not have. The standup then shows 'Blockers: None', /slack replies never looks at the open escalation threads, and the retro sweep and counts see nothing, while decisions are still waiting in the main clone.
  - Proof: Scratch repo: thread row added in a worktree is listed only there; primary lists nothing. threads.sh:40 path is cwd-relative, so clone and worktree never share state (rituals.md:27 runs jobs in worktrees)
- `_threads/threads.sh:40` (medium): A same-repo /drive runs every later command from its own worktree, and the thread file path is relative, so an escalation is recorded inside that worktree. The reply check (drive Phase 0.5, /slack replies, the standup) runs from the primary clone and sees nothing, so the owner's reply in the thread is not picked up. Releasing the worktree deletes the record.
  - Proof: self-isolate acquire, threads.sh add in worktree, list in primary clone empty rc=0; drive/SKILL.md:639 passes no --file
- `_journal/compact.sh:185` (medium): journal-compact cannot run in a linked git worktree (where isolated sessions work): it says the directory is not a git repository, because .git there is a file.
  - Proof: Ran compact.sh in a git worktree add checkout: 'does not look like a git repo (no .git)' rc=2; code tests -d .git at line 185
- `_journal/compact.sh:185` (medium): Compaction refuses to run in a linked git worktree, where .git is a file, which is where this suite often works.
  - Proof: Same run: compact.sh in a linked worktree exits 2 'no .git'; journal-compact/SKILL.md passes git rev-parse --show-toplevel
- `memory-to-skill/scripts/find-memory-dir.sh:73` (medium): The memory folder is derived from the current directory, but Claude Code derives it from the git repository and shares it across worktrees and subdirectories. Run from either, /memory distill reports there is no memory to review and stops, and memory-lint says there is nothing to lint and exits 0.
  - Proof: Public memory docs say the folder derives from the git repository; from a subdir the script exits 1 and memory-lint says nothing to lint, rc=0.
- `memory-to-skill/scripts/find-memory-dir.sh:73` (medium): /memory distill reports no memory to review for any clone whose path contains a dot, underscore or similar character (every .claude/worktrees checkout): only slashes are converted when building the memory folder name.
  - Proof: Ran find-memory-dir.sh: keeps '_' and '.', rc=1; public sessions docs say every non-alphanumeric character becomes '-'.
- `drive/scripts/claim-pr.sh:22` (low): The claim script's header still promises it never takes over a claim, but the acquire it calls now does take over a claim judged stale. A caller trusting the header (planning step, PR claim step) can displace another session's claim without expecting it; the script's stdout prints only 'claimed:<id>' and its commit message does not say the claim was reclaimed.

## Wanted

- Every claim, release, revive, post-merge and escalation step works from a linked worktree; a takeover builds a claim PR the gate merges, and lifecycle.md says what acquire does.

## Test that is red today

- BATS: claim-pr.sh over a stale claim while holding another task yields a PR that claim-takeover.sh admits.

## TLDR

- Fourteen findings, mended; the takeover claim PR, `lifecycle.md` and the parked revive are the ones new since v10.14.0.
- A takeover claim commit holds one task file, so the PR gate admits it.
- Claim, release, post-merge, escalation, compaction and memory steps work from a linked worktree.

## Context

- Isolation puts each claim and `/drive` run in a linked worktree; the verbs, drive and ritual files were written for one checkout.
- `acquire` began to take over stale claims in T20261230-324379, after v10.14.0; `claim-pr.sh` and `lifecycle.md` did not follow.

## Root cause

- Worktree isolation (T20261020-260751) was added around steps that name `main`, `.git/` and paths relative to the current directory: an oversight, not a choice.
- `claim-pr.sh` has put release and claim in one commit since 7fd81d40 (T20261211-156876); the automatic takeover met it only later.

| Cause | File |
| --- | --- |
| release and claim in one commit | `drive/scripts/claim-pr.sh` |
| a new claimant per claim worktree | `task/verbs/claim.md` |
| `git checkout main` | `drive/SKILL.md` (post-merge steps) |
| cwd-relative state | `_threads/threads.sh` |

## Solution

- Takeover: `claim-pr.sh` runs `acquire` first; on a takeover it skips `release-others`, names the kept claims (`still-held:`), keeps `In Progress` and commits the one file.
  - Rejected: letting the gate admit two files (the gate is the narrow part and another job's folder).
- Claim identity: `/task claim` and `release` use one claim desk per clone (`.claude/worktrees/tclaim-desk`), and `task_claim.sh held` lists the claims of every working tree.
  - Rejected: one identity for all worktrees of a clone: parallel `/drive` runs would free each other's claims.
- `claim.md` calls `claim-pr.sh` instead of its own steps, so no `git checkout main` and no glob `git add`.
- Post-merge: `drive/scripts/post-merge.sh`; `classify-change.sh` and `verify-close.sh` measure against `origin/<default>`.
- Threads live in the main working tree; `compact.sh` accepts a `.git` file; the memory folder follows the repository.
- Revive: `stage.sh` lists a moved task file and the parked path; `/task new` stages from the tree that holds the file.

## Test plan

- `tests/drive_claim_pr.bats` (takeover over the real `claim-takeover.sh`), `tests/worktree_steps.bats`, `tests/task_claim.bats` and the tests of each changed script.

## Done criteria

- [x] A takeover claim PR is admitted by the gate: `tests/drive_claim_pr.bats` "a takeover of a stale claim while holding another task"
- [x] A second `/task claim` frees the first: `tests/worktree_steps.bats` "claim from the clone's claim desk"
- [x] Post-merge works from a linked worktree: `tests/worktree_steps.bats` "post-merge: from a linked worktree"
- [x] A revived parked task lands with its row: `tests/worktree_steps.bats` "stage after a revive"
- [x] Threads, compaction, memory folder: the three tests of the same name in `tests/worktree_steps.bats`
- [x] `lifecycle.md` says what `acquire` does: `lifecycle.md:93`

## Closed (2026-12-30)

- Shipped in [PR #957](https://github.com/xinzweb/ccxp-skills/pull/957). All findings mended; none was left.
- Changed behaviour against v10.14.0, for the version number:
  - `/task claim` and `release` work from the clone's claim desk (`task_claim.sh desk`; a second live session of one clone is told `seat-held:` and claims in a task worktree), so "release what this clone holds" means the desk's claim; a claim made in another tree is listed by `status`, not freed.
  - `claim-pr.sh` acquires before `release-others` and, on a takeover, releases nothing.
  - `threads.sh` keeps its file in the main working tree; a file left inside an old worktree is not read.
  - `classify-change.sh` and `verify-close.sh` default to `origin/<default>` when it exists.
- `task_claim.sh release` now also finds a parked task.
- Additive: `task_claim.sh desk`, `task_claim.sh held`, `drive/scripts/post-merge.sh`.
- Not verified: no live Claude Code session was used to confirm the memory folder name; the encoding follows the finding's reading of the public docs.
- Left, not in the findings and in another job's folder: `pr/verbs/address.md` (the claim-PR steps) and `pr/verbs/land.md` (split-out work) still say `git checkout main`.
- Quality regression (shellcheck_warning,shellcheck_info,file_loc): the delta is against another task's record with other files; each touched script has the same shellcheck count as on main, and the lines counted include the long existing `task_claim.sh` and drive skill.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; red tests written and seen red before the fix
- Verification (`/check done`): by hand, the test files named above
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
