---
status: In Progress
estimation: 2
source: T20261001-995405 decision (a)
related: T20261001-995405
type: feature
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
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

- New `verification-before-completion/SKILL.md` (follow `skill-conventions`; keep the skill-score ratchet green): three modes with concrete checks (untested test-plan items, skipped CI jobs, PR body vs diff drift, post-merge dispatch needs, the 7.0 close sweep).
- Swap `drive/SKILL.md` Phase 3.6, Phase 7.0, the audit-block line, and `address-pr/SKILL.md` §2.a to `ccxp-skills:verification-before-completion`; update README row and count, `dev/quality/skill-scores.json`.
- **Alternatives rejected**: keep superpowers (adds a dependency, no ccxp-specific coverage); extend design-score/quality-probe (measurement tools, wrong job).

## Test plan

- [ ] `grep -rn "superpowers:verification-before-completion" drive/SKILL.md address-pr/SKILL.md` returns nothing
- [ ] lint, skill score and plugin validate pass; related bats files pass

## Done criteria

- [ ] Skill exists and is referenced from the three sites (`grep` above)
- [ ] README and skill-score baseline updated (CI skill-score ratchet green)
