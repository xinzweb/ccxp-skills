---
status: Done
estimation: 2
source: T20261001-995405 decision (a)
related: T20261001-995405
type: feature
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-119141: Vendor a native `verification-before-completion` skill and swap the three superpowers call sites

## TLDR

- **Type**: feature
- **Problem**: `superpowers:verification-before-completion` is the last hard-gate `superpowers` dependency in `drive` and `address-pr` (`drive/SKILL.md:385`, `:526`, `:537`; `address-pr/SKILL.md:157`).
- **Solution**: write a native skill with pre-PR, post-merge and PR-loop modes carrying the ccxp-specific checks, then swap the call sites, as done for `tdd` and `diagnosing-bugs`.

## Problem

- T20261001-995405 decided option (a) (see its `## Research findings`): native checklist, per the maintainer preference in T20260923-292618.
- No ready `mattpocock/skills` equivalent exists, so this is original prose, not a port.

## Solution

- **Per-site decision** (the scoping asked for a prototype with a per-site fallback to superpowers). No A/B against superpowers was run (it is not installed in this clone), so the decision rests on coverage: the native skill is a strict superset of the iron rules, with a mode per site. All sites swap, no site keeps superpowers: `drive` Phase 3.6 (`pre-pr`), `drive` Phase 7.0 and its audit-block line (`post-merge`), `address-pr` §2.a (`pr-loop`). The prototype was then dogfooded on its own PR (Phase 3.6 run below); revert a site to superpowers if a later retro finds the native checklist misses something it caught.
- New `verification-before-completion/SKILL.md` (follow `skill-conventions`; keep the skill-score ratchet green): three modes with concrete checks (untested test-plan items, skipped CI jobs, PR body vs diff drift, post-merge dispatch needs, the 7.0 close sweep).
- Swap `drive/SKILL.md` Phase 3.6, Phase 7.0, the audit-block line, and `address-pr/SKILL.md` §2.a to `ccxp-skills:verification-before-completion`; update README row and count, `dev/quality/skill-scores.json`.
- **Alternatives rejected**: keep superpowers (adds a dependency, no ccxp-specific coverage); extend design-score/quality-probe (measurement tools, wrong job).

## Test plan

- [x] `grep -rn "superpowers:verification-before-completion" drive/SKILL.md address-pr/SKILL.md` returns nothing (grep exit 1)
- [x] lint, skill score and plugin validate pass; related bats files pass (`readme_skill_count`, `lint_refs`, `lint_links`, `lint-docs`: 0 failures; `skill_score.py --check`: ok; `claude plugin validate .`: passed)

## Done criteria

- [x] Skill exists and is referenced from the three sites: `verification-before-completion/SKILL.md`; `drive/SKILL.md` Phase 3.6, 7.0, audit block; `address-pr/SKILL.md` §2.a
- [x] README and skill-score baseline updated: `README.md` table row + count 61, `dev/quality/skill-scores.json` (100), `dev/quality/script-exemptions.txt`; ratchet green locally

## Closed (2026-12-11)

- Shipped in PR #70.
- Met: all test-plan and done-criteria items above, verified locally; CI results are on the PR.
- Unverified: no head-to-head against superpowers; revisit at the next `/retro` skill-grading pass.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (prose skill, README, baselines)
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 (dogfooded in `pre-pr` mode) + 7.0 + /address-pr §2.a
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): per PR review result
