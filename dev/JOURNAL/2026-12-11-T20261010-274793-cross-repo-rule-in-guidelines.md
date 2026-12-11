---
status: Done
estimation: 1
source: this conversation, 2026-10-10
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261010-274793: Add the cross-repo rule to the conventions layer and guidelines

## Problem

- **Type**: chore
- The rule (fresh local clone, branch, PR in the target repo; never `cd` into an existing clone) exists only in `drive/SKILL.md` Phase 1.5 (lines ~132-189, 85, 335, 575) and `gotchas.md:33`.
- It is missing from `repo-conventions/SKILL.md`, `repo-conventions/templates/guidelines.md`, `dev/guidelines.md` and `lifecycle.md`.
  - `lifecycle.md:51` and `:178-195` mention target-repo without saying how to work in it.
- Candidate homes (pick one in design):
  - A "Cross-repo work" subsection in `repo-conventions/templates/guidelines.md`, mirrored in `dev/guidelines.md`.
  - `lifecycle.md` after line 195, with the guidelines linking to it.
- Root cause (why we missed it): the rule lived in one skill (`/drive`), not in the conventions layer every consumer repo and non-`/drive` workflow reads.
  - Add a short root-cause note to the task's design doc and the fix PR.
  - Propose prevention: a rule that binds more than one skill must live in the conventions layer (guidelines/lifecycle) with skills linking to it, and a periodic audit (or lint) for rules found in only one SKILL.md.
- Done: the rule is stated once in the chosen home, `drive/SKILL.md` and `gotchas.md` link to it, `dev/guidelines.md` mirrors the template, and the prevention step is recorded.

## TLDR

- Home chosen: the existing `## Multi-repo` section of `repo-conventions/templates/guidelines.md`, mirrored verbatim in `dev/guidelines.md`. Its bullet 2 already says "today's rule lives in `drive/SKILL.md` Phase 1.5; T20261010-274793 moves it" — a placeholder this task fills.
- Rule stated once there (3 bullets: fresh clone, never `cd` into an existing clone, branch + PR in the target). `lifecycle.md` (after "Pointer convention", line ~195) and `drive/SKILL.md` Phase 1.5 and Phase 3 link (`gotchas.md` needs no change, see Solution) to it instead of restating.
- Root cause: a rule binding more than one workflow lived in one SKILL.md. Prevention: such rules live in the conventions layer, skills link. The periodic audit/lint for single-SKILL rules is filed as a follow-up task, not built here.

## Context

- Verified on main (2026-12-11): `dev/guidelines.md:98` and `repo-conventions/templates/guidelines.md:98-102` carry only a stub bullet pointing back at `drive/SKILL.md`; `lifecycle.md:53,197-200` mention target-repo without how to work in it.
- Line numbers in the task Problem (drive ~132-189, 85, 335, 575) are stale; the rule is in `drive/SKILL.md` Phase 1 `cross-repo` verdict (~line 101) and Phase 1.5 (lines ~156-210), plus `gotchas.md` only for gh quirks (the cited `gotchas.md:33` is a different topic now).
- Budget: `dev/guidelines.md` is 106 lines / 6.5 KB vs cap 200 / 8 KB; ~4 bullets (<0.9 KB) fits.

## Solution

- Pick one home — the guidelines `## Multi-repo` section (template + mirror) — because every consumer repo copies the template and every workflow (not just `/drive`) reads guidelines. Replace the stub bullet with: (1) work in another repo happens only in a fresh ephemeral clone (`/tmp/<task-id>-<slug>-target`), (2) never `cd` into an existing local clone (it may be another session's live working tree), (3) branch + PR in that clone, clean up explicitly after merge; details in `drive/SKILL.md` Phase 1.5.
- Wire links: `lifecycle.md` gets one bullet under "Pointer convention for consumer repos" linking the rule; `drive/SKILL.md` Phase 1.5 opens with "Rule: guidelines `## Multi-repo`" (keeps mechanics, drops nothing); the `/drive` Phase 3 cwd-discipline paragraph (`drive/SKILL.md:348`, the `/tmp/cc-<repo>-<purpose>-<epoch>` reinforcement) links it. `gotchas.md` needs no change: its only cross-clone entry (shallow-clone `gh pr create`, `gotchas.md:33`) is a gh quirk, not this rule; the path pattern used is the Phase 1.5 `/tmp/T<id>-<slug>-target` one.
- Alternatives rejected: (a) rule only in `lifecycle.md` — consumers read their own guidelines, and a link-only hop is easily missed; (b) duplicate full text in all four files — that is the drift this task exists to stop.
- Prevention: record the principle in the guidelines bullet ("a rule that binds more than one skill lives here; skills link") and file a follow-up task for the audit/lint (not built here; scope is 1 point).

## Test plan

- [x] `python3 repo-conventions/scripts/lint_links.py` link check and markdown lint on touched files; `wc` budget check on `dev/guidelines.md`.
- [x] `diff` of the Multi-repo section between template and `dev/guidelines.md` shows identical rule bullets.

## Done criteria

- [x] Rule stated once in `repo-conventions/templates/guidelines.md` `## Multi-repo` — verified by grep for "fresh clone".
- [x] `dev/guidelines.md` mirrors it — verified by diff of that section; file stays under 200 lines / 8 KB (`wc`).
- [x] `lifecycle.md`, `drive/SKILL.md` Phase 1.5 and Phase 3 link to it — verified by grep for the heading anchor.
- [x] Prevention recorded: principle in the guidelines bullet; follow-up audit/lint task filed in `dev/TODO/` and staged.

## Closed (2026-12-11)

- Shipped in the cross-repo rule PR (claim #83, design #84); the rule now lives once in `repo-conventions/templates/guidelines.md` `## Multi-repo`, mirrored in `dev/guidelines.md` (110 lines / 6979 bytes, under the 200 / 8 KB cap). `lifecycle.md` gained a `## Cross-repo work` pointer; `drive/SKILL.md` Phase 1.5 and Phase 3 link to it. `gotchas.md` needed no change (see Solution).
- Root cause: a rule binding more than one workflow lived in one SKILL.md (`/drive`), not the conventions layer consumers read. Prevention principle recorded in the guidelines bullet.
- Follow-up filed: T20261211-215788 (audit/lint for single-SKILL rules), staged next iteration and at the queue front.
- Verified: section diff template vs mirror identical; skill_score check passes; lint-docs clean. Repo-wide lint_links has 6 pre-existing broken links in `dev/TODO/queue.md` (not touched here).

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — docs-class
- Verification (`superpowers:verification-before-completion`): yes — checks above
- Systematic debugging (`superpowers:systematic-debugging`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes — design review, 4 findings fixed
