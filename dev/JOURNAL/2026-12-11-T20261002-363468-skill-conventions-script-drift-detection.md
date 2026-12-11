---
status: Done
scheduled: 2026-10-12
estimation: 2
source: follow-up from T20260924-159109 (skill-to-app design)
related: T20260924-159109, skill-conventions §9
claimed_by:
claimed_role:
---

# T20261002-363468: Detect drift between a bundled `scripts/` helper and the SKILL.md prose it replaced

## Problem

- `skill-conventions/SKILL.md` §9 ("Deterministic logic → bundled scripts")
  requires a behavior-parity test **before** a script replaces SKILL.md
  prose, but nothing re-checks parity **after** — if a later edit changes
  the SKILL.md workflow step's documented behavior without updating the
  script it delegates to (or vice versa), the two silently diverge and
  nothing catches it.
- `skill_score.py`'s `untested_scripts()` check
  (`untested_scripts()` in `skill-conventions/scripts/skill_score.py`) verifies a script *has*
  a test, not that the SKILL.md prose and the script still agree on what
  that test should assert.

## Context

- Surfaced during T20260924-159109's design research — no existing check
  does staleness/drift comparison between a `scripts/` file and the
  SKILL.md section that invokes it.
- One real precedent for *realized* drift (not just theoretical risk):
  `dev/JOURNAL/2026-09-22-T20260914-359646-todo-next-as-local-script.md`
  documents function names diverging between the design doc and the
  shipped script during that very port.

## TLDR

- Decision: **small lint, no git-history tooling.** Add one finding to the existing
  `skill_score.py --coverage` contract: `unreferenced-script:<file>`.
- It fires when a non-exempt `<skill>/scripts/*.sh|py` is named by no `SKILL.md` in the
  repo and by no other non-test file in its own skill dir (the prose stopped invoking it).
- Baseline-ratcheted: the 2 real orphans today are seeded into
  `dev/quality/skill-coverage-baseline.txt` via `--coverage-write` (a deliberate one-time
  addition for a new check; entries may only shrink after).
- Scope honesty: this catches structural drift (script no longer invoked by any prose),
  not behavioral drift; the latter stays with the §5 tests.
- Reverse direction (SKILL.md cites a missing script) already ships as `missing-script:`.
- Behavioral parity stays with the §5 test suite; §9 gets a "keep both sides in the same
  edit" sentence.

## Solution

- **Chosen: coverage finding.** Association script <-> SKILL.md is by filename, which
  `SKILLS_ROOT_REF_RE` already relies on, so no marker comment or naming convention needed.
- The "named by any SKILL.md" test needs a repo-wide text scan (one read of all SKILL.md
  files, passed into `coverage_skill`); the per-skill sibling scan stays local.
- Check lives in `coverage_skill()` (`skill-conventions/scripts/skill_score.py`), next to
  `untested-script:`; same exemption list (`dev/quality/script-exemptions.txt`) applies.
- Verified today: running the prototype over the repo gives exactly 2 orphans
  (`rca/scripts/midweek-add.sh`, `repo-conventions/scripts/migrate-estimation-to-points.sh`);
  helpers like `todo/scripts/_lib.sh` are referenced from sibling scripts so stay quiet.
- Docs: one sentence in `skill-conventions/SKILL.md` §9 pointing at the finding.

### Alternatives rejected

- **Git-history lint** (script changed without SKILL.md in the same commit): breaks on
  squash/rebase merges, fires on every legitimate script-only bug fix, needs a per-script
  section mapping. High noise for a weak signal.
- **Convention-only** (a pointer comment in each script): nothing enforces it; 4 skills
  today, but it rots the same way the prose does.
- **Generic doc/code sync framework**: out of scope per the task.

## Files changed

| File | Change |
|---|---|
| `skill-conventions/scripts/skill_score.py` | add `unreferenced-script` finding in `coverage_skill()` |
| `skill-conventions/scripts/test_skill_quality.py` | fires on synthetic orphan, silent on referenced one |
| `dev/quality/skill-coverage-baseline.txt` | add the 2 current orphans |
| `skill-conventions/SKILL.md` | one sentence in §9 (stay under the size ratchet) |

## Test plan

- [x] Design doc picks one approach and states why (lint vs. convention-only): TLDR + Solution above.
- [x] Unit test `test_unreferenced_script_flagged` in `skill-conventions/scripts/test_skill_quality.py`
      fires on a synthetic orphan and stays silent on a referenced one.
- [x] `python3 skill-conventions/scripts/skill_score.py --coverage --coverage-check dev/quality/skill-coverage-baseline.txt` exits 0.

## Done criteria

- [x] Design resolved into a concrete Solution: `## Solution` above.
- [x] Lint shipped and baselined: `skill_score.py` `coverage_skill()` plus `dev/quality/skill-coverage-baseline.txt`.
- [x] §9 note added: `skill-conventions/SKILL.md` §9.

## Closed (2026-12-11)

- Shipped in the implementation PR (see git log for T20261002-363468): `unreferenced-script:<file>` coverage finding in `skill_score.py`, test `test_unreferenced_script_flagged`, 2 orphans baselined (`rca/midweek-add.sh`, `repo-conventions/migrate-estimation-to-points.sh`), §9 sentence.
- Decision: small lint, not git-history tooling or convention-only. Covers structural drift only; behavioral parity stays with the §5 tests.
- Quality regression (design_score): the 71 score is the kind-scaled docs-class design for a 2-point task against the code-class rubric; threshold 70 passed, no code-class sections needed for a lint this small.
- Follow-ups: none. Left for the owner: the 2 baselined orphans (delete or re-wire).

## Skills invoked

- TDD: yes, test written with the code, code-class
- Verification: yes, ratchets (`--check`, `--coverage-check`) and unit tests green
- Systematic debugging: no, did not get stuck
- Receiving code review: yes, design PR #72, 4 findings addressed
