---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Claims are lost, refused or released by the skills themselves"
---

# T20261231-891167: Claims are lost, refused or released by the skills themselves

## Problem

- Claim identity and staleness are judged from the wrong place (the claim desk, the checked-out HEAD, one lock path), and a second claim releases the first.
- Field lessons l12, l13, l17, l18, l20 (December 2026): two sessions that share one clone also share one claimant id, so `claim-pr.sh` without `--keep` drops the other session's claim. Seen again on `a7296c0d` in a scratch repo: the second claim set the first task back to `Open`.
- `_session/task_claim.sh:606` (medium; new): A live session can lose its task to a plain acquire or to the reclaim sweep. The per-clone lock is taken only by acquire and the claim desk. So after the session that claimed ends and a new session works on in the same clone, the lock reads dead and the verdict is 'orphan'. An In Progress task with no active PR is then reclaimable at once: commit age is not looked at and the live session registered in that clone is never consulted. Since plain acquire now takes over a reclaimable claim, another clone on the host displaces the holder without --force. The session README says a live holder is never stolen early.
  - Checked: Scratch: clone A acquired under a short-lived pid, a new session registered in clone A and listed live; clone B read reclaimable and plain acquire took the claim over.
- `_session/task_claim.sh:468` (medium; new): The staleness verdict reads commit activity from the checked-out HEAD, not from the default branch as documented. In a clone that is behind (diverged, on a feature branch, or only fetched), a holder's recent commits are invisible and a live claim is judged reclaimable. The sweep wrapper fetches before judging, saying that is the activity the verdict reads, but a fetch does not move HEAD.
  - Checked: Scratch: a fresh commit naming the task on origin/main, fetched but not merged, read reclaimable; after a fast-forward it read live. The log call names no ref.
- `task/verbs/claim.md:36` (medium; new): /task claim takes the claim from the clone's claim desk, a different claimant identity from the worktree /drive makes. After a claim, /drive on the same id in the same session is refused as held by another live session, and /task list and /task next count the claim as a peer's. So the drive step of /support run (claim, then /drive) cannot proceed, and neither can claiming a task and then asking /drive to finish it.
  - Checked: Scratch origin and clone with a stub gh: claimed from the desk, then in the same session preflight in the task worktree said held (rc 10) and the ready check said claimed by a live session (rc 5). Matters less than severe: nothing is lost and releasing the claim first unblocks it.
- `ipm/SKILL.md:119` (medium; still open since 2026-12-30, line as of f95e4da8): IPM step 3.4 claims each grilled candidate with claim-pr.sh, which always releases every other claim of the same clone. Only the last candidate stays claimed, so the earlier ones are pickable by another session (the thing the step says it prevents), and claimed in-progress carry-overs lose their claim, go back to Open and vanish from ipm-carry.sh.
  - Checked: Ran the IPM step 3.4 command in a scratch repo: each call released the previous claim; the claimed In Progress carry-over went back to Open and only the last task stayed claimed.
- `drive/SKILL.md:496` (medium; new): Driving a blocker inline cannot be done as written. The parked goal task must keep its status, but the blocker's claim step (the documented claim script) releases every other claim of the same worktree, so the goal goes back to Open and unclaimed in the blocker's claim commit and another session can pick it. The blocker steps (Phase 2 to 5) name no claim step either.
  - Checked: Claimed goal then blocker in one tree: goal went back to Open and unclaimed in the blocker's claim commit. The claim step does document --keep, but the blocker section does not point to it.
- `_session/reclaim_sweep.sh:81` (low; new): The sweep never frees a stale claim whose status carries narration (for example 'Review - PR open'), although the reclaim verdict accepts such a status. It also skips the other statuses of a removed clone, which the README says are reclaimable at once. Those claims stay and the task stays hidden from task picking.
- `_session/task_claim.sh:939` (low; new): Acquire on a task file without a frontmatter block (an old-format task) reports 'acquired' with exit 0 but writes nothing, so the caller believes it holds a claim that does not exist.
- `task/verbs/claim.md:77` (low; still open since 2026-12-30, line as of f95e4da8): claim.md says a claim may set status Design, but acquire always writes 'In Progress'; release.md then defaults to 'Open', so claiming and releasing a designed task loses its Design status. Checked 2026-12-31: partly mended. The claim half is mended (`claim-pr.sh` keeps Design); the command in `release.md` still passes Open.
- `drive/scripts/claim-pr.sh:85` (low; still open since 2026-12-30, line as of f95e4da8): A second claim of the same task in the same clone fails while the earlier local claim branch is still there (for example after a release, or a merge that did not delete it). The release script already allows for such a leftover branch; the claim script does not.

## Wanted

- A live session keeps its claim; `/drive` after `/task claim` in the same session works; claiming several candidates or a blocker releases nothing else; staleness reads the default branch.

## Test that is red today

- BATS: claim two tasks in one clone, both stay claimed; claim on the desk then drive from a worktree is not refused; a holder's commits on `origin/main` count while the clone is behind.
