---
status: Done
estimation: 1
source: conversation with the owner, 2026-10-07
related: T20261006-227360
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261007-104557: /refresh skill — diff-since-last-look + skill-suggestion report for a task/PR/issue

## TLDR

- **Type**: feature
- **Problem**: revisiting a task/PR/issue means hand-diffing the repo and re-reading everything; stale citations are caught only by luck
- **Solution**: new report-only `/refresh <T<id>|PR#|issue#>` skill backed by `refresh/scripts/refresh.sh`, which lists what changed since the item was last touched, flags stale citations in its text, and lists the skill catalog for a judgment pass

## Problem

- **Type**: feature
- No skill currently answers "what's changed in the repo since I last touched
  this task/PR/issue, and what should I update as a result" — a session has
  to manually `git log`/diff and re-read everything from scratch each time
  it revisits something.
- New `/refresh` skill, taking a `T<id>` / PR number / GitHub issue number:
  - Diff from when that item was last opened/touched to the current `HEAD` —
    surface what's new in the repo and what in the item now looks stale as a
    result (e.g. a stale `file:line` citation, a referenced script that moved,
    an assumption the diff invalidates).
  - Review the item's own content against the current skill catalog and
    suggest better-fitting skills to apply (one may not have existed, or been
    as well-scoped, when the item was first written).
  - Summarize the proposed updates — report, don't silently auto-apply.
- Concrete motivating case: while driving T20261006-227360, editing
  `drive/SKILL.md` in-place shifted every line number in the file, which
  broke two pre-existing `drive/SKILL.md:426,636` citations inside
  `autopilot/SKILL.md` — caught only by manual review, not by any skill.
- Open design questions for `/incept`/`/drive` time (not resolved here):
  - What "last opened" means per id-type — a task's last frontmatter edit vs.
    its creation commit; a PR's base-branch divergence point; an issue's
    creation vs. its last comment.
  - Whether v1 is report-only (recommended start) or also auto-fixes
    mechanical staleness (e.g. line-number drift) — auto-fixing risks
    silently papering over something that actually needs human judgment.

## Context

- No existing skill covers this: a search of the skill directories finds nothing named refresh or since (verified 2026-12-11 on main `92f2cf6`).
- Name (`/refresh`), input kinds (T-id, PR number, issue number) and "report, don't auto-apply" are fixed by the task text above; only the open questions below are decided here.

## Solution

- **Decided: v1 is report-only.** No auto-fix of line drift (the task's own recommendation); a later task may add `--fix` for mechanical cases.
- **Decided: "last touched" per kind**, overridable with `--since <ref|date>`:
  - `T<id>`: the last commit that touched its task file (`git log -1 -- dev/TODO|JOURNAL/<id>-*`), so a frontmatter edit counts as a look.
  - PR: the PR's `updatedAt` from `gh pr view`.
  - issue: the issue's `updatedAt` (last comment or edit) from `gh issue view`.
  - For the date kinds the script resolves the first `HEAD` commit at or after that time as the baseline.
- **Script `refresh/scripts/refresh.sh`** (deterministic part, §9), prints four sections:
  - `SINCE`: baseline commit and date;
  - `CHANGES`: `git log --oneline` since baseline (capped) and the count of changed files;
  - `STALE`: every `path:line` or backticked repo path cited in the item text is classed `gone` (path no longer exists, with a rename hint from `git log --diff-filter=R`), `drifted` (cited `:line` in a file changed since baseline) or `changed` (path touched since baseline);
  - `SKILLS`: name and description of each skill in the catalog, for the model to match against the item.
- **`refresh/SKILL.md`** adds the judgment pass: read the item against `SKILLS`, suggest better-fitting skills, then print one summary of proposed edits. It never writes to the item.
- **Alternatives rejected**:
  - auto-fix of drift: could paper over a change needing human judgment;
  - PR base-branch divergence point as "last look": says nothing about when a person last read the PR.

## Test plan

- [x] `tests/refresh.bats` on a throwaway git repo: T-id baseline is the last commit touching the task file; a cited file renamed after the baseline reports `gone` with a hint; a cited `file:line` in a modified file reports `drifted`; an untouched path reports nothing; `--since` override; PR/issue kinds via a fake `gh`; bad argument exits 2.
- [x] `skill_score.py --check dev/quality/skill-scores.json` passes with the new skill at 70 or more; `skill_score.py --coverage --coverage-check` shows no new gap.
- [x] README row added and the skill count bumped.

## Done criteria

- [x] `/refresh T<id>` prints the four sections: `tests/refresh.bats` (T-id and section tests).
- [x] Stale cited paths and lines are flagged: `tests/refresh.bats` (gone and drifted tests).
- [x] PR and issue numbers work: `tests/refresh.bats` (fake `gh` tests).
- [x] Report-only, never edits the item: `refresh/SKILL.md` Important Notes and a bats test that the task file is unchanged after a run.
- [x] Skill conventions met: README row and count in `README.md`, baseline entry in `dev/quality/skill-scores.json`, coverage clean.

## Root cause

- No skill owns "what changed since I last looked": the motivating case is the line shift in `drive/SKILL.md` that broke the `drive/SKILL.md:426,636` citations in `autopilot/SKILL.md` (T20261006-227360), caught only by manual review (verified in this task's Problem section; assumed not re-checked against git history).

## Repo file references

| File | Change |
|------|--------|
| `refresh/SKILL.md` | new skill |
| `refresh/scripts/refresh.sh` | new deterministic report script |
| `tests/refresh.bats` | new tests |
| `README.md` | row and skill count |
| `dev/quality/skill-scores.json` | new baseline entry |

## Skills invoked

- skill-conventions: yes (structure, README, baselines)
- TDD: yes, tests written with the script
- Verification (`verification-before-completion`): yes, bats, score, coverage, plugin validate

## Closed (2026-12-11)

- Shipped in PR #80: `refresh/SKILL.md`, `refresh/scripts/refresh.sh`, `tests/refresh.bats` (11 tests), README row and count 62, skill-scores baseline.
- Baseline for PR/issue is the newest commit at or before `updatedAt` (the design said "first at or after"; before is the correct diff base).
- Not done by design: auto-fix of drift (v1 is report-only); no plugin version bump.
- Follow-ups: none filed.
