---
status: Done
estimation: 3
source: owner request 2026-12-17 (decision d100000184 follow-up; "110 go")
related: T20261217-263461
type: feature
description: Fold /repo-conventions into /repo as `/repo conventions`, keep the old name as a deprecated alias
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-108227: Fold `/repo-conventions` into `/repo conventions`

## Problem

- **Type**: feature
- Owner (2026-12-17): "can we refactor /repo-conventions into /repo skills?"
- Proposal approved in conversation ("110 go"): `/repo conventions [args]` runs the existing conventions logic; `/repo-conventions` stays as a deprecated alias that prints a one-line notice and still works; the change is MINOR (a new command plus a deprecation; nothing is removed).
- Done:
  - `/repo conventions [check|sync|show|setup ...]` works with every current sub-mode;
  - `/repo-conventions [args]` prints the notice and then does the same;
  - registry row `repo-conventions-alias` (`since: next`, `remove in: next MAJOR`) and the removal task T20261217-263461 exist;
  - every doc that names the skill says `/repo conventions`; tests cover routing and the alias; `claude plugin validate .` reports zero warnings; the lints and the ratchets pass.

## Design

Design approved in-conversation 2026-12-17 (owner: "110 go"); no separate design PR.

- **Router shape** (`skill-conventions/router-recipe.md`): `repo/SKILL.md` gets a `conventions` row and a short workflow that reads `repo/verbs/conventions.md`; the old skill body moves there unchanged except the verb names, the relative paths and one added sentence in the guidelines rules that marks Multi-repo, Release & Versioning and Deprecations as optional sections.
- **`repo/SKILL.md` stays within its 8 KB body budget** (`skill_score` size ratchet, baseline 100): the new verb adds about 700 bytes, paid for by tightening wording elsewhere in the file (`switch` steps, `scan`, Important Notes); no rule, exit code or test-pinned phrase is dropped, and the merged "Read-only toward every repo" bullet is covered by the `switch` bullet ("in any repo").
- **Nothing else moves.** The scripts (`repo-conventions/scripts/*`) and templates (`repo-conventions/templates/*`) stay where they are: tests, CI, actions and other skills name those paths, so none breaks. The removal task decides their final home.
- **Alias** (`repo-conventions/SKILL.md`): description `Use when the user types /repo-conventions: deprecated alias ...`; step 1 runs `repo-conventions/scripts/deprecated.sh` (the one source of the sentence), step 2 follows `repo/verbs/conventions.md` with the arguments unchanged.
- **Notice**: `/repo-conventions moved to /repo conventions; this alias is deprecated and will be removed in the next major release.`
- **Guard**: `lint_task_aliases.py` also blocks new uses of `/repo-conventions` (message names `/repo conventions`); the three files that must name it carry exemptions with `remove_by` the removal task.
- **Version**: MINOR (new command, deprecation announced); no release, bump or tag here.

## Test plan

- `tests/repo_conventions_alias.bats`: routing (hint, description, verb file, sub-modes, every named script and template still exists) and the alias (frontmatter, order of the two steps, one-line notice, sourceable helper, registry row and removal task).
- `repo-conventions/scripts/test_lint_task_aliases.py`: the new name is flagged as a command, never as a path.
- Ratchets: `skill_score.py --check`, `--coverage --coverage-check`, `lint_deprecations.py --all`, `lint_task_aliases.py --all`.
- `claude plugin validate .` with zero warnings.

## Closed (2026-12-17)

- PR #641 merged: `/repo conventions [check|sync|show|setup ...]` routes to `repo/verbs/conventions.md`; `/repo-conventions` is a deprecated alias that prints `/repo-conventions moved to /repo conventions; this alias is deprecated and will be removed in the next major release.` and then follows the same verb file.
- Scripts and templates stayed under `repo-conventions/`, so no path broke; `dev/DEPRECATIONS.md` row `repo-conventions-alias` (since `next`, remove in `next MAJOR`) and the parked removal task T20261217-263461.
- Three independent review rounds found stale pointers to the old SKILL.md, bare template paths in the moved body and undocumented wording tightening in `repo/SKILL.md`; all fixed in the PR, with a guard test.
- Verified: 12 bats tests for routing and the alias, the alias lint and its 21 tests, the registry lint, the skill score and coverage ratchets, `claude plugin validate .` with zero warnings.
- MINOR under the new rubric (new command plus a deprecation); no release, bump or tag was made.

## Skills invoked

- `/address-pr`, `/task new` (filing rules), `/drive` close mechanics (`close-move.sh`, `verify-close.sh`)
