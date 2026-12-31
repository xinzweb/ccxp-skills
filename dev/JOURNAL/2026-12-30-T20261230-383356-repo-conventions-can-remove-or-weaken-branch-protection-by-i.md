---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "/repo conventions can remove or weaken branch protection by itself"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-383356: /repo conventions can remove or weaken branch protection by itself

## Problem

- Solo or team mode is guessed by loose greps over the policy text, and protection is written without reading what is there.
- `repo-conventions/scripts/mode.sh:64` (severe): Solo mode is detected by two loose substring greps over the whole document ('no ci' and 'direct.to.main'). A team policy such as 'No direct-to-main pushes. No CI skips' reads as solo (the first grep also matches 'no circumstances' or 'no circular'). `/repo conventions setup --yes` with no policy argument, meant to preserve the current policy, then runs `mode.sh solo`, which deletes branch protection on main and rewrites the section to 'push directly to main'.
  - Proof: Ran mode.sh solo on a copy with 'No direct-to-main pushes. No CI skips' and stub gh: GET then DELETE protection, doc rewritten to push directly to main; setup step 3 uses the same greps (needs --yes, as the finding states).
- `repo-conventions/scripts/mode.sh:168` (medium): Switching to solo treats any 404 from the classic protection DELETE as success and never looks at rulesets on this path. On a repo whose main is protected by a ruleset, it rewrites the doc to 'push directly to main' and reports protection disabled, while the ruleset still applies.
  - Proof: Ran mode.sh solo with doc saying team, stub: rules has pull_request, DELETE returns 404: 'main protection disabled', exit 0; only call was the DELETE.
- `repo-conventions/scripts/mode.sh:163` (medium): Switching to team PUTs a fixed protection body without reading the existing protection, so stricter settings already on main (named required checks, required approvals, restrictions) are replaced by no checks, 0 approvals and admins exempt. The prompt only says 'enable protection'. It also undoes item 7 of the section it writes ('Enable required_approving_review_count: 1').
  - Proof: Ran mode.sh team with a doc reading solo and stub protection present: PUT with contexts [], enforce_admins false, 0 approvals, restrictions null, with no GET of the existing protection first (only the rulesets read).

## Wanted

- The mode comes from an explicit marker; protection is read first, never deleted or weakened without the owner naming that change.

## Test that is red today

- BATS: a policy saying 'No direct-to-main pushes. No CI skips' is detected as team.

## Closed (2026-12-30)

All three findings were reproduced with stubs and are mended in `repo-conventions/scripts/mode.sh`.

- The mode is read from one marker inside the policy section, `<!-- branch-policy: solo|team -->`
  (`mode.sh detect`; `/repo conventions setup` uses it). Without it the answer is `unknown`: protection is
  left as it is and the owner is asked. The task's test sentence therefore reads as `unknown` unmarked,
  not as `team`: no wording decides the mode.
- Classic protection and rulesets are read before any write. A 404 other than "Branch not protected" is
  an error, not "unprotected".
- `team` creates classic protection only where there is none; existing protection is left as it is and
  summarised (including whether it requires a pull request).
- `solo` removes classic protection only with `--remove-protection`, and stops at a blocking or
  unreadable ruleset.

Behaviour changes against 10.14.0:

- `mode.sh solo --yes` alone no longer deletes protection (exit 3).
- A policy section without the marker is `unknown`; `setup solo` or `setup team` writes the marker.
- `mode.sh team` no longer rewrites protection that is already there.

Left as is: this repo's own `dev/guidelines.md` has no marker (a repo's policy text is its owner's).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate skill run - the new tests in `tests/mode.bats` seen failing first
- Verification (`/check done`): no separate skill run - bats, the ratchets and the merge gate
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no - each review finding is checked against the code
