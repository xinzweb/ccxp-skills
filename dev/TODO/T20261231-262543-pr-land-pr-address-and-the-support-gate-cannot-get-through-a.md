---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "/pr land, /pr address and the support gate cannot get through as written"
---

# T20261231-262543: /pr land, /pr address and the support gate cannot get through as written

## Problem

- A written step or a gate fails on a state the flow itself creates: detached HEAD, a rebased or filtered branch, an unfetched base, a submodule bump.
- `address-pr/scripts/rebase-pr.sh:41` (medium; new): The conflict rebase cannot run in the worktree the verb itself sets up for a standalone run. The verb checks the PR branch out detached, and the rebase script refuses a detached HEAD with exit 3, which the verb turns into NEEDS INPUT, even for a conflict it could have resolved.
  - Checked: Scratch clone checked out detached as the verb says: the rebase script printed refusing to rebase HEAD and exited 3.
- `pr/verbs/address.md:242` (medium; new): A conflicting or behind PR cannot be rebased by a standalone run that follows the file's own isolation rule: that rule checks the PR out detached in a worktree, and the rebase script refuses a detached HEAD with exit 3, which the step treats as NEEDS INPUT. The plain 'git push --force-with-lease' of the same step would not work from a detached HEAD either.
  - Checked: Sandbox detached worktree: rebase-pr.sh refused 'HEAD' with exit 3 and push --force-with-lease failed too. Step b's wording 'clean clone' conflicts with the isolation rule and is the only way round.
- `pr/verbs/land.md:138` (medium; new): Updating an open PR fails once the default branch has moved: step 5 rebases the already pushed branch, then pushes it without force, which git rejects. The skill forbids --force, so there is no permitted way on, and the local branch is left rebased.
  - Checked: Sandbox with a local bare remote: fresh-base check --rebase rebased the pushed branch (exit 0), then the plain push was rejected as non-fast-forward; land.md forbids --force.
- `address-pr/scripts/pre-merge-check.sh:66` (medium; new): In a repository whose all-tests workflow filters pull_request by paths (or paths-ignore), a PR that the filter skips, such as a docs-only claim or close PR, never gets the check and can never pass the merge gate. The same happens when the all-tests job has a different display name. The advice to wait, rebase or push does not help.
  - Checked: Read the gate: it looks only for an all-tests job key and the word pull_request, reads no path filter or job name, and blocks when no check is named exactly all-tests. Not run against GitHub.
- `address-pr/scripts/review-threads.sh:139` (medium; new): Review threads answered with 'Addressed in <sha>' are left unresolved, with no message, when the clone has not fetched the current base commit of the PR (the base branch moved since the last fetch). The loop keeps reading BLOCKED until the safety valve stops it, and no step says to fetch the base.
  - Checked: Read the resolve path (no fetch, errors hidden) and ran the commit test: passes with the base commit present, fails silently with a base sha the clone does not have.
- `_support/gate-pr.sh:27` (medium; still open since 2026-12-30, line as of f95e4da8): The support merge gate blocks a support PR for ever in a clone that already ran it once, as soon as the PR branch is rebased or amended: the fetch into refs/remotes/support-gate/pr-N has no '+', so git rejects the non-fast-forward update and the gate answers 'could not fetch PR head'. /pr address rebases PRs and runs this gate again.
  - Checked: the fetch refspec still has no '+': in a scratch origin the second fetch of pull/7/head after an amend exited 1, which the gate turns into 'could not fetch PR head'
- `gcpr/scripts/gcpr-prep.sh:274` (medium; still open since 2026-12-30, line as of f95e4da8): A change that moves a submodule pointer is always blocked by the secrets check as an unscannable binary, so /pr land cannot land a submodule bump (it is told to leave the blocked path out).
  - Checked: Sandbox submodule bump: secrets-check blocks the path as unscannable-binary uncommitted, and also unscannable-unreadable once committed.
- `drive/SKILL.md:154` (medium; still open since 2026-12-30, line as of f95e4da8): drive says /task next excludes lint-frozen tasks so auto-pick needs no freeze check (also line 114: it 'only surfaces free, unfrozen tasks'). It does not. A bare /drive can pick a lint-frozen task, never runs the freeze gate (preflight.sh only checks an explicit id), and opens a claim PR that cannot merge in a repo with the frontmatter lint check.
  - Checked: Sandbox with a lint workflow and a lint-frozen task: lint_frozen.sh says frozen, yet todo-next.sh --skip-gated picks it, bare preflight says go, ready-gate says ready and claim-pr.sh claims it; drive/SKILL.md still says /task next excludes frozen tasks.
- `pr/verbs/land.md:99` (low; still open since 2026-12-30, line as of f95e4da8): Step 3.5 (split unrelated commits) cannot be followed where step 1 put the run: in the isolation worktree `git checkout main` is refused while the primary clone is on main.
- `pr/verbs/land.md:5` (low; still open since 2026-12-30, line as of f95e4da8): The self-isolation line says step 3 renames the worktree branch, but step 3 says to stay on any branch that is not main. The PR is opened from a timestamp branch named t<ts>-land and a --branch hint is ignored.
- `pr/verbs/land.md:8` (low; new): On a detached HEAD two rules disagree: the isolation text says a new branch is needed there and, when already isolated, to stay and let step 3 make it, while step 1 says any assess exit 2 means stop. Step 3 has no detached case: its 'not main, stay on it' rule applies.
- `drive/SKILL.md:603` (low; still open since 2026-12-30, line as of f95e4da8): The cross-repo close block commits on a new branch and calls gh pr create without ever pushing the branch, so the command fails in a non-interactive shell when run as written.

## Wanted

- Each of these states has a way forward that the skill names and that breaks no rule of its own.

## Test that is red today

- BATS: `rebase-pr.sh` works in the detached worktree the verb makes; `gate-pr.sh` fetches a rebased head; updating an open PR after main moved ends pushed.
