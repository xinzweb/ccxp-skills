---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Commits and rebases carry content the user did not mean to send"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-380895: Commits and rebases carry content the user did not mean to send

## Problem

- The land, sweep, queue and rebase helpers build from whatever the working tree or HEAD holds, not from the intended change on top of the fetched default branch.
- `pr/verbs/land.md:5` (severe): /pr land, run from an ordinary clone that is behind origin/main, stages the reversal of other people's merged commits. The carry-over `git diff origin/main --binary | git apply --index` diffs the old working tree against the freshly fetched origin/main, so every commit the clone lacks comes across as a deletion or revert and ends up in the PR.
  - Proof: Reproduced with local bare origin: clone one commit behind, edit a.txt, self-isolate acquire, then the line-5 diff|apply: staged 'M a.txt' and 'D colleague.txt'.
- `ccxp/scripts/reclaim-sweep-pr.sh:53` (severe): The reclaim sweep stages all of dev/TODO/*.md, so any uncommitted or new task-file edit of the owner in that clone is committed with the reclaim, pushed and put in a PR that the skill then sends to /pr address as a 'pure status-change, auto-merge tier' PR. Nothing stops it when the tree is dirty (git checkout main carries the edits along).
  - Proof: Ran the script copy with stub sweep and gh: pushed branch commit holds T1 plus the owner's T2 edit and an untracked T3 draft
- `_gh/land.sh:45` (medium): land.sh branches from whatever HEAD is checked out and never compares it with --base. /task bottom (and /task stage when it runs in place) creates no branch off main first, so a queue reorder run from a feature branch pushes that branch's unfinished commits and opens them in the 'queue bookkeeping' PR, which the verb then says to auto-merge. task/verbs/top.md step 1 warns about exactly this and branches off origin/main; bottom and stage do not.
  - Proof: Bare remote, stub gh, HEAD on feature with unpushed commit: land.sh pushed both commits (PR diff has code.sh); bottom.md has no branch-off-main step, unlike top.md step 1
- `task/verbs/bottom.md:44` (medium): A queue PR opened from a feature branch carries that branch's commits: bottom.md (and stage.md when '/drive' or '/task new' pass --no-isolate) create the queue branch from the current HEAD. The PR is then treated as a pure queue change that auto-merges. top.md branches off origin/main for exactly this reason.
  - Proof: Scratch repo on a feature branch: bottom.sh then the verb's land.sh line (stub gh): PR branch carried 'feat: unreviewed work' and app.py.
- `address-pr/scripts/rebase-pr.sh:33` (medium): The queue conflict resolver silently discards a PR's reorder of dev/TODO/queue.md: a moved line is neither 'deleted' nor 'added', so the default branch's order wins, the PR commit becomes empty and is dropped, and the script still reports success (rebased-queue, exit 0). The verb then force-pushes and says 'both sides kept'. A line the PR inserted at the top is likewise appended at the bottom, inverting its priority.
  - Proof: Scratch repos with a copy of rebase-pr.sh: reorder lost (A B C2 C E, 0 commits over main) and URGENT moved to the bottom, both rebased-queue rc=0; needs a queue conflict and loses order, not code.
- `pr/verbs/address.md:242` (medium): For a PR whose base branch is not main (for example a release branch), following the conflict step rebases it onto origin/main and force-pushes, pulling main's commits into the PR.
  - Proof: Read address.md step b (rebase-pr.sh with no argument), rebase-pr.sh base=${1:-main}, and step a's base_ref use; grep found no gate in entry-gate that excludes non-main base PRs.
- `pr/verbs/land.md:34` (medium): In an ordinary clone, /pr land on a branch that already has an open PR opens a second PR instead of handing off to the existing one. The always-on self-isolation turns the committed work into uncommitted changes on a new branch before assess runs, so `ahead-pr:<n>` (and `ahead-no-pr`) can never be reached there.
  - Proof: Reproduced with stub gh: assess in the clone gave ahead-pr:7; after acquire and the line-5 carry-over, assess in the worktree gave BRANCH=t...-land AHEAD=0 STATE=dirty.
- `gcpr/scripts/gcpr-prep.sh:117` (medium): 'assess' looks up PRs with --state all. A branch whose only PR is already merged or closed, with new commits, is reported as having a PR; /pr land then hands off to that old PR and the new commits are never pushed or proposed.
  - Proof: gh stub returning 7: assess prints ahead-pr:7 from a --state all lookup that never reads the PR state; land.md then creates no new PR.

## Wanted

- A PR holds exactly the change asked for: no reversal of merged commits, no unrelated task edits or branch commits, the PR's own base branch and queue order kept.

## Test that is red today

- BATS: from a clone one commit behind origin/main, the carry-over of /pr land stages only the local edit.

## Closed (2026-12-30)

Shipped in [PR #962](https://github.com/xinzweb/ccxp-skills/pull/962) (it replaces #960, which met a conflict).

- Every finding was reproduced by a red test in `tests/intended_change.bats` (real local bare repositories) and mended. `bottom` and `stage` are one fault: `bottom.md` now branches off `main`, and `land.sh` rebuilds a branch made from a feature branch.
- Two rounds of independent review found faults in the first version (stale-clone claims, a same-second edit lost, merged-main history carried back, fork PRs, folder landings); all are mended.
- Changed against 10.14.0: `land.sh` exits 4 where it used to push more than was asked; `rebase-pr.sh` exits 20 on two different queue orders.
- Left: `/task stage` run in place from a feature branch still ends on its `docs/stage-*` branch; a queue note moved without any task moving may take the base's place.
- Not proven here: no live `/pr land` or reclaim sweep against GitHub.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, red tests first (followed as written, not loaded through the Skill tool)
- Verification (`/check done`): suites run and read before the PR; not loaded through the Skill tool
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, the review's findings were right and mended
