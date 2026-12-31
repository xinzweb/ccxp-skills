---
status: Done
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A pull request can merge against a hold, without review, or on an unprotected branch"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261231-251909: A pull request can merge against a hold, without review, or on an unprotected branch

## Problem

- The merge path trusts a gate that does not check the thing: text stripping hides a hold line, the loop leaves before the review, open findings of an earlier run are not looked at, and team mode reports protection it never added.
- `address-pr/scripts/hold-gate.sh:42` (severe; new): A PR whose description says not to merge is read as not held when an earlier line mentions the HTML comment opener in inline code and nothing closes it. Comments are stripped before inline code, so every later line is dropped and the merge goes ahead against the hold.
  - Checked: Piped bodies through the hold gate's two functions: the plain do-not-merge body is held; the same line after an inline-code comment opener is not held.
- `pr/verbs/address.md:226` (medium; new): A pull request can be merged without the independent review. The loop starts with the hard gate and leaves the loop as soon as the gate passes and the PR is mergeable. The review (step d) is only reached on the BLOCKED branch, and the gate no longer asks for any review. A PR with green CI, ticked boxes and no threads goes straight to notify and merge, and the notice says the review was addressed. merge.sh asks for a review only for another author's PR.
  - Checked: Read the loop: a passing gate plus mergeable exits before step d, and the notice says the review was addressed. Mitigated: the same file's Important Notes require a fresh review after any push, and check done pr-loop requires the review to cover the head sha.
- `pr/verbs/address.md:288` (medium; new): Review findings that were posted but never answered are skipped on a later run. When a session stops after posting a report with real findings, the next run gets 'reviewed <sha>' and is told to go on to approval and merge. Only trusted-author PRs use the check that tells open findings from a clean review.
  - Checked: Read the address verb, the review-state script and the merge script: reviewed <sha> says skip to approval and merge for own PRs whatever the report held. The no-unanswered-finding line sits in the approval section and nothing reads the posted report to enforce it.
- `repo-conventions/scripts/mode.sh:148` (medium; new, caused by the mending of 30 and 31 December): Where main has classic protection that does not require a pull request (for example only a force-push block), switching to team rewrites the policy to 'Never push directly to main' without adding the requirement, and the next run reports 'already in team mode ... verified live' although direct pushes are still accepted. Any classic protection is counted as team (line 148), and the team path leaves it as it is (line 165); before the mend a solo-to-team switch wrote the pull request requirement.
  - Checked: Fake gh with protection that requires no pull request: switched to team with no write, second run said 'verified live'; the pre-fix script wrote the requirement on a solo-to-team switch.
- `address-pr/scripts/has-lgtm.sh:43` (low; still open since 2026-12-30, line as of f95e4da8): An LGTM can count for a commit the author had not seen: the 'pushed at' time is the commit's creation time (a plain push leaves no timeline event), so a commit made before the LGTM but pushed after it still gets the bot approval path.
- `address-pr/scripts/merge.sh:113` (low; still open since 2026-12-30, line as of f95e4da8): merge.sh without --match-head re-runs the ownership gate for our own PR but ignores its 'owned by another session' answer (exit 21): it merges anyway. A claim takeover or other diff-dependent PR that no longer qualifies (holder live again, extra commits pushed) reads exit 21 with admitted=gh-user, so the pin requirement is bypassed too and another session's claim or task is merged over.
- `pr/verbs/address.md:438` (low; still open since 2026-12-30, line as of f95e4da8): Two rules disagree on when a fresh review is due: step d keys it to the reviewed head SHA and rejects timestamps, the closing notes key it to the review comment being older than the latest push.
- `pr/verbs/address.md:438` (low; new): Two rules for when a new review is due contradict each other: one says the review is keyed to the head commit and not to a timestamp, the other says a new review is dispatched only when the last review comment is older than the latest push.

## Wanted

- No merge happens while the description says not to, before an independent review of the head commit, or with unanswered findings; team mode verifies that a pull request is required before it says so.

## Test that is red today

- BATS: `hold-gate.sh` holds a body whose earlier line has an unclosed comment opener inside inline code; `mode.sh team` on classic protection without required reviews does not report success.

## Design

- Hold gate: inline code and comments are read left to right; a comment opener that nothing closes is text; title and body are read apart.
- One review rule, in `pr/verbs/address.md` §2.d and enforced by `merge.sh` for every author: our clean review of the head commit, and the merge pinned to that commit. The loop ends only after it. The two older rules are gone.
- `merge.sh` without `--match-head` stops on the entry gate's "owned by another session".
- `has-lgtm.sh`: the head is not older, for an LGTM, than its first check suite; with no check suite no LGTM counts.
- `mode.sh team`: counts as team only where a pull request is required; on classic protection without it, the requirement is added and read back.

## What a user will notice

- `/pr address` now reviews every PR before it merges, claim and docs PRs too, and an earlier run's open findings are answered first.
- `merge.sh` called by hand on a PR with no clean review says so and does not merge.
- A repository with no CI check gets no approval from a plain `LGTM`.

## Same pattern elsewhere

- `pre-merge-check.sh` (unchecked boxes) is safe. `design-score` and the test-plan matcher strip only closed comments. No other caller ignores the entry gate's exit 21.
- Found, not mended: a code mark indented four or more, which GitHub shows as plain text, still opens a hidden block and can hide a later hold. A first mend hid more than it showed; a full Markdown reader in the gate is not worth it.

## Known limits

- A code fence that is never closed hides the rest of a description. Inside a list item GitHub ends it with the item, so a hold after that list is shown but not read.
- The `mode.sh` write to classic protection is proven against a stand-in `gh` only.
- A commit that sat on another branch before keeps that branch's check time.
- An armed auto-merge is not re-checked by GitHub after a later push: the address verb says to disarm first; nothing enforces it.

## Closed (2026-12-31)

- Shipped in the pull request that holds this close. Every finding is mended.
- Quality regression (shellcheck_warning): both warnings were in the touched files before (`review-state.sh` `HERE`, `mode.sh` `API=put`); the delta is against another task's record with other files.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; red tests written and seen red before the mend
- Verification (`/check done`): by hand, the test files changed here
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
