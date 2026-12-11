---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: follow-up of T20261010-274793 (root-cause prevention)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-215788: Audit or lint for rules that live in only one SKILL.md

## TLDR

- **Type**: chore
- **Problem**: nothing checks the guidelines rule "a rule that binds more than one skill lives in the conventions layer; a rule found in only one SKILL.md is a gap" (`dev/guidelines.md:102`, `## Multi-repo`, cross-repo bullet).
- **Solution**: a report-only script `retro/scripts/single-skill-rules.sh`, run weekly as a new `/retro` Phase 4g step; findings are listed, never auto-fixed, never fail CI.

## Problem

- T20261010-274793 found the cross-repo rule lived only in `drive/SKILL.md`, invisible to every consumer repo that reads the conventions layer (`dev/guidelines.md:95-102`).
- The prevention rule was written down but has no detector, so the next single-home rule is found by accident again.
- Evidence (verified): a prototype run of the heuristic below on this repo (2026-12-11) lists 35 candidate lines, including `drive/SKILL.md:350` ("always clone fresh ... never reuse another session's clone").

## Context

- Friction is felt at `/retro`, which already has audit-style phases that report and file tasks (`retro/SKILL.md` Phase 4c skill quality, 4e external scan, 4f persona review).
- Skill rules are prose, so detection is a heuristic; a precise "binds other workflows" test needs judgment.

## Solution

- **Decision: audit step (retro Phase 4g) backed by a script, not a CI lint.**
  - The detector is a heuristic with false positives; a CI lint would need a baseline of ~35 existing findings and would block unrelated PRs on a judgment call.
  - A weekly audit surfaces candidates to a human (or `/retro`'s agent) who decides: move the rule to guidelines/`lifecycle.md` and link it, or dismiss it.
  - Consistent with the task text: findings are reported, not auto-fixed.
- `retro/scripts/single-skill-rules.sh [--repo-root DIR] [--limit N]`: scans `*/SKILL.md` outside frontmatter and code fences. A line is a candidate when it:
  - is imperative (never, always, must, do not, hard rule);
  - binds others (names two or more other skills, or uses a scope phrase such as "every session", "any repo");
  - does not already link the conventions layer (guidelines, lifecycle, engineering-standards, gotchas);
  - has no near-duplicate (at least 5 and 50% of its significant words) in another SKILL.md or in `dev/guidelines.md`, `lifecycle.md`, `engineering-standards.md` or `gotchas.md` (the conventions layer the filter treats as already-homed).
- Always exits 0; prints `<file>:<line><TAB><text>` rows and a `candidates: N` summary on stderr.
- `/retro` Phase 4g: run it, triage the top few, and file at most one `Category: quality` task per real gap; add a `## Single-home rules` report section.
- **Alternatives rejected**:
  - CI lint with baseline ratchet: too noisy for a heuristic, and a ratchet entry per existing line is busywork.
  - LLM-only audit with no script: not repeatable and costs tokens every week; the script does the deterministic pass.
  - Auto-moving rules into guidelines: a rule's real scope needs human judgment.

## Test plan

- [ ] `tests/single_skill_rules.bats`: fixture repo with one single-home rule (reported), one rule duplicated in two skills (silent), one linking guidelines (silent), one inside a code fence (silent), plus an exit-0 check and usage error exit 2.
- [ ] Run the script on this repo and confirm output is non-empty and exits 0.
- [ ] Skill-score and coverage ratchets, `bats` on the new file, markdown lint pass in CI.

## Done criteria

- [ ] A periodic audit lists imperative rules that appear in exactly one SKILL.md yet bind other workflows; findings reported, not auto-fixed: `retro/scripts/single-skill-rules.sh`, `retro/SKILL.md` Phase 4g, `tests/single_skill_rules.bats`.
- [ ] Measurable bar: the run on this repo reports `drive/SKILL.md:350` and prints at most `--limit` (default 40) rows, so a human can triage it: checked in the PR test plan by running the script.
- [ ] Decision recorded in the task (audit step vs lint, and why): `## Solution` above (audit step; lint rejected as a noisy heuristic).
