---
status: Done
scheduled: 2026-12-14
estimation: 1
source: T20261211-179014 survey of ipm/SKILL.md (epic E2)
description: ipm: script step 2's cron-mode eligibility filter
claimed_by:
claimed_role:
---

# T20261212-157032: ipm: script step 2's cron-mode eligibility filter

## TLDR

- **Type**: chore
- **Problem**: `/ipm` step 2's `CCXP_CRON_MODE=1` filter is a pure predicate over task frontmatter, re-derived from prose each run (`ipm/SKILL.md:97`), and `tests/ipm_cron_eligibility.bats` only greps that prose.
- **Solution**: `ipm/scripts/ipm-eligible.sh <task-file>...` prints one verdict line per file; SKILL.md calls it once; the bats file tests the script on fixtures.

## Problem

- **Type**: chore
- Step 2's `CCXP_CRON_MODE=1` filter (Design with estimation, or Open with Retro source and estimation and no Category: quality) is a pure predicate over frontmatter. Script it (`ipm-eligible.sh <task-file>...`) and re-point `tests/ipm_cron_eligibility.bats`, which today greps the prose.
- Evidence (verified): `ipm/SKILL.md:97` holds the rule as prose; `tests/ipm_cron_eligibility.bats:6-8` greps that line; `ls ipm/scripts` shows only `ipm-carry.sh` and `ipm-cut.sh`.
- Follow `skill-conventions` §9 (`skill-conventions/SKILL.md:73`): script under `ipm/scripts/`, SKILL.md step shortened to one call, behaviour identical.

## Context

- Sibling T20261212-277861 (`ipm/scripts/ipm-cut.sh`, merged) and `ipm/scripts/ipm-carry.sh` set the layout: same `_ipm_*_fm` frontmatter reader, tab-separated output, `if BASH_SOURCE == $0` guard per `dev/guidelines.md` Script Standards.
- The `Category: quality` tag is free text in a task's description (`retro/SKILL.md:371`), not a frontmatter key (`category` is not on the `lint_tasks.py` allowlist), so the script looks for that literal text anywhere in the file.
- Task text names the bats cases for `tests/ipm.bats`, but the existing prose test lives in `tests/ipm_cron_eligibility.bats`; the script tests go there (re-pointed), as the dispatch brief states.

## Solution

- `ipm/scripts/ipm-eligible.sh <task-file>...`: one line per file, tab separated: `eligible<TAB>id<TAB>reason` or `excluded<TAB>id<TAB>reason`, where `id` is the `T<8 digits>-<6 digits>` prefix of the file name (empty if absent). A missing file prints `missing<TAB>path` and the exit is 3 at the end; no arguments exits 2.
- Rule, identical to the prose: `status: Design` with a non-empty `estimation:` is eligible; `status: Open` with `source:` beginning `Retro`, a non-empty `estimation:` and no `Category: quality` text is eligible; every other task is excluded. The script does not read `CCXP_CRON_MODE`: interactive runs skip the filter in prose, cron runs call the script.
- SKILL.md step 2: the eligibility bullet becomes one call plus a one-line statement of the rule; the pool-thinning and interactive bullets stay.
- Alternatives rejected:
  - Filter inside `ipm-carry.sh`: carry reads a fixed candidate set, while this filter runs on the step 2 pool built from `/task next` and the staged stub.
  - Read `CCXP_CRON_MODE` in the script: it would make the script a no-op in interactive runs and hide the rule from tests.

## Test plan

- [x] Unit: cases in `tests/ipm_cron_eligibility.bats` for Design with and without estimation, Open with Retro source with and without estimation, with `Category: quality`, plain Open, other statuses, missing file, usage.
- [x] Prose: the SKILL.md case asserts the call is present and the old prose rule is gone.
- [x] Regression: `bats tests/ipm.bats tests/ipm_current.bats tests/ipm_cron_eligibility.bats tests/skill_script_contract.bats`; `skill_score.py --check` stays green.

## Done criteria

- [x] The script lands with bats cases (`ipm/scripts/ipm-eligible.sh`, `tests/ipm_cron_eligibility.bats`).
- [x] SKILL.md prose replaced by a call (`ipm/SKILL.md` step 2 "Cron-mode eligibility filter").
- [x] Behaviour identical: every status and source combination of the prose rule maps to the same verdict (`tests/ipm_cron_eligibility.bats` verdict cases).
- [x] No real `/ipm` run; fixtures in a bats temp dir only (scope limit).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `ipm/scripts/ipm-eligible.sh` | whole file | new script |
| `ipm/SKILL.md` | 95-99 | step 2 filter bullet becomes one call |
| `tests/ipm_cron_eligibility.bats` | whole file | prose greps re-pointed to script cases |
| `ipm/scripts/ipm-cut.sh` | 33-39 | frontmatter reader reused in style |

## Closed (2026-12-15)

- Shipped in PR #486 (claim PR #485): `ipm/scripts/ipm-eligible.sh`, `tests/ipm_cron_eligibility.bats` re-pointed from prose greps to 16 script and SKILL.md cases, `ipm/SKILL.md` step 2 filter bullet replaced by one call (293 lines, unchanged count). The design section was written after the claim (design PR skipped: the task text states the scope), design score 79/100.
- Met: all four done criteria (verify: `bats tests/ipm_cron_eligibility.bats tests/skill_script_contract.bats` 30/30, `skill_score.py --check` and `--coverage --coverage-check` green, all 12 CI checks green on the merged head).
- Review: three independent reviews; findings were minor (`--help` line range and usage prefix, case-sensitivity tests) and were fixed before merge; the last review was a clean bill. Noted and kept: Design without estimation and non-Open/Design statuses are reported `excluded`, matching the old "Eligible:" list.
- Quality regression (design_score): probe delta -4 against the previous record (83 to 79); the design section was written after the claim to clear the 70 gate and the sibling's design carried an extra code-only section, no code-quality metric regressed (shellcheck 0).
- Quality probe: shellcheck clean.
- Follow-ups: none new. Open sibling from the same survey: T20261212-181194 (ipm-weekly skeleton and stamping).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the script (behaviour-preserving extraction), red run observed on the SKILL.md case first
- Verification (`ccxp-skills:verification-before-completion`): yes, test, score and CI gates run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, 3 minor findings fixed, 0 pushbacks
