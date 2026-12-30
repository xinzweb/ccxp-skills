---
status: In Progress
estimation: 5
source: Owner, 2026-12-30
type: feature
related: [T20260928-101526]
description: Add /check skills (full self-check of the plugin, findings filed as tasks) and once_per quarter for routines
claimed_by: cc1-9f320372:ebc2c9243e1f1634
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-617903: Quarterly self-check: `/check skills` and `once_per: quarter`

## TLDR

- **Type**: feature
- **Problem**: nothing repeats the September whole-plugin review, and no routine can run each quarter.
- **Solution**: verb `/check skills` (script, reviewers, proof by somebody else, tasks) and schedule keys `once_per: quarter`, `from`, `usage: green`.

## Problem

- Owner, 2026-12-30: 「655 查 而且 每季度 自动检查一次，问题直接排任务。」 Check everything once more the way it was done in September, this time with the dispatcher rules (ccxp-agent) too; afterwards once a quarter by itself; what is found goes straight into tasks.
- The September review (`dev/quality/skill-review-2026-09-28/`) was done by hand once; no verb repeats it. `/retro` Phase 4c looks at one skill a week.
- `agent-pairing/scripts/routine-config.py` refuses `once_per: quarter` ("once_per must be day or week"), so no routine can run it each quarter.

Done looks like:

- `/check skills` runs the whole review and files the findings as tasks; it mends nothing by itself.
- A routine with `once_per: quarter` is due once in a quarter, with a missed run caught up in the same quarter.
- This task builds both. The first full run is a separate job.

## Context

- What exists: the September report (`dev/quality/skill-review-2026-09-28/README.md`), `skill-conventions/scripts/skill_score.py` (structure score and coverage ratchets), `/retro` Phase 4c (one skill a week), `agent-pairing/scripts/routine-due.sh` (day and week windows).
- Use: the quarterly routine, or by hand before a release.
- Design given with the owner's yes on 2026-12-30 (job brief), so no separate design PR.

## Root cause

- `agent-pairing/scripts/routine-config.py` accepted only `once_per: day` and `week`; the window keys came with the schedule engine itself (`b41c8bb3`): deliberate, a quarter was never asked for before.
- The September pass was a one-off job; its method was never written down as a verb.

## Solution

1. Script part, no tokens: `check/scripts/skills_check.py scan` gives one JSON (broken paths, commands, flags, switches and defaults, deprecated names, caps, missing tests, open feedback, lessons that came back, last review's record, batches, open and parked tasks).
2. Reviewers (`sonnet`, read only, at most 12 units a batch) judge what a script cannot; every severe or medium finding, the script's too, is checked by another agent.
3. `skills_check.py gate` enforces it: unproven findings are dropped and counted, findings are grouped by cause, at most 12 new tasks, existing tasks get a line.
4. The verb files the tasks, stages them (severe on top), writes `dev/quality/skill-review-<date>/` and tells the owner at most 10 lines. It mends nothing.
5. Routine: `once_per: quarter` (first allowed day, catch-up inside the quarter), `from: <date>` and `usage: green`; example `skills-quarterly` with `from: 2027-04-01` (this quarter's pass is run by a job).
6. A lesson saved twice with the same words is now counted (`hud/scripts/lessons.sh`), else a lesson that came back could not be seen.

Alternatives rejected:

- A workflow or one large reviewer: the plugin does not fit one context, and a finder that proves its own finding proves nothing.
- A new skill `/skill-review`: `/check` is the router for checks; a new name adds a description to every session.
- Letting the run mend what it finds: the owner asked for tasks; a mend goes through `/drive`.
- Cron outside the routines: a second scheduler with no claim, no catch-up and no usage wait.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `check/verbs/skills.md` | all | the verb |
| `check/scripts/skills_check.py` | all | `scan` and `gate` |
| `check/SKILL.md` | frontmatter, verbs table | router row |
| `agent-pairing/scripts/routine-config.py` | `SCHEDULE_KEYS`, `rows` | new keys and values |
| `agent-pairing/scripts/routine-due.sh` | `rt-quarter-key`, `rt-usage-waits`, `rt-key` | when a quarterly routine is due |
| `agent-pairing/scripts/routine-native-plan.sh` | schedule mapping | quarter as a cron line |
| `agent-pairing/routines.examples.yml` | `skills-quarterly` | ready entry |
| `agent-pairing/rituals.md` | "Schedule keys" | docs |
| `hud/scripts/lessons.sh` | `lessons-seen` | count repeats |

## Test plan

- [x] `tests/check_skills.bats`: scan finds each kind of fault in a small fixture plugin; gate drops unproven findings, caps at 12, refuses a group without a red test.
- [x] `tests/routine_due.bats` (quarter tests, fixed clocks), `tests/routine_check.bats`, `tests/routine_native_plan.bats`.
- [x] `tests/check_router.bats` (router row), `tests/lessons.bats` (repeat counted).
- [x] Trial: scan on the whole repo, the full way on 3 skills as a dry run.
- [x] Installed 10.14.0 with the new keys: only that routine is dropped.

## Done criteria

- [x] `/check skills` is offered by the router and its verb file runs scan, reviewers, proof, gate, tasks (`tests/check_router.bats`, `check/verbs/skills.md`).
- [x] The script part and the gate are tested (`tests/check_skills.bats`).
- [x] A routine with `once_per: quarter` is due once a quarter and catches up inside it (`tests/routine_due.bats`).
- [x] The example entry cannot fire before 2027-04-01 and waits outside GREEN usage (`tests/routine_due.bats`, `agent-pairing/routines.examples.yml`).
- [x] The verb states the cost measured on the trial (`check/verbs/skills.md`, section Cost).

## Trial (2026-12-30)

- Script part on the whole repo: 83 units in 18 batches, about 10 seconds. First version: 42 medium findings, most of them false (router verbs run by a script, a rename table, a switch name built in Python). Tuned; now 0 medium, 13 low (over-cap, untested).
- Full way on `drive`, `slack`, `routine`, dry run: one reviewer found 1 severe, 10 medium, 9 low; a second agent proved 10 of the 11 severe and medium ones and left 1 unclear; the gate made 6 task drafts. Nothing was filed. The first full run is a separate job.
- Judged: the proven ones are real (the checker reproduced them or quoted the contradicting lines) and worth a task; severities ran high, so a checker may now lower one.
- The independent review of the PR found that live code beside an alias `SKILL.md`, and a folder with none, were in no batch (20 units); fixed, with a test on this repository.
- The reviewer's failed `cd` made test repositories in the caller's folder (removed with `trash.sh`): the briefs in the verb now guard against it.
- Installed 10.14.0 with an entry using the new keys: that routine alone is dropped, with a warning; `check` exits 1. So the entry goes into a routines file only after the release that has these keys.
