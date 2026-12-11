---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: follow-up of T20261010-274793 (root-cause prevention)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-215788: Audit or lint for rules that live in only one SKILL.md

## Problem

- **Type**: chore
- T20261010-274793 found the cross-repo rule lived only in `drive/SKILL.md`, not in the conventions layer every consumer repo reads.
- Prevention rule (now in the guidelines `## Multi-repo` bullet): a rule that binds more than one skill lives in guidelines/`lifecycle.md`, skills link to it.
- Nothing checks this yet.

## Done

- [ ] A periodic audit (a `/retro` step) or a lint lists imperative rules ("never", "always", "must") that appear in exactly one SKILL.md yet bind other workflows; findings are reported, not auto-fixed.
- [ ] Decision recorded in the task: audit step vs lint, and why.
